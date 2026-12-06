import 'dart:async';
import 'dart:isolate';

import 'package:logging/logging.dart';

final _log = Logger('online.link');

/// Cuts a running [matchLinkPattern] from outside (the page was left).
class LinkMatchHandle {
  void Function()? _onCancel;
  bool _cancelled = false;

  bool get cancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _onCancel?.call();
  }
}

/// Matches a plugin's link pattern against a link. Injected through a
/// provider so tests can fake it.
typedef LinkMatcher = Future<bool> Function(
  String pattern,
  String input, {
  LinkMatchHandle? handle,
});

/// Starts the matching isolate. [onExit] / [onError] get the isolate's end.
typedef LinkSpawner = Future<Isolate> Function(
  SendPort send,
  String pattern,
  String input,
  SendPort onExit,
  SendPort onError,
);

const _readyMessage = 'ready';
const _errorMessage = 'error';

/// The isolate body: says it is ready, then answers with the match result
/// (a pattern that does not compile answers an error).
void _entry(List<Object> message) {
  final send = message[0] as SendPort;
  send.send(_readyMessage);
  try {
    send.send(RegExp(message[1] as String).hasMatch(message[2] as String));
  } on Object {
    send.send(_errorMessage);
  }
}

/// The default spawner.
Future<Isolate> spawnLinkIsolate(
  SendPort send,
  String pattern,
  String input,
  SendPort onExit,
  SendPort onError,
) => Isolate.spawn<List<Object>>(
  _entry,
  [send, pattern, input],
  onExit: onExit,
  onError: onError,
);

/// True when [pattern] matches [input] within [bound] (counted from the
/// isolate's ready signal). False on no match, timeout, spawn over
/// [spawnCap], a pattern that fails to compile, or any error. The match runs
/// in its own isolate, killed at once on timeout, cap, error or
/// [handle]`.cancel()`, so a pattern that backtracks forever holds no core.
/// Never logs its arguments: one outcome word only.
Future<bool> matchLinkPattern(
  String pattern,
  String input, {
  Duration bound = const Duration(milliseconds: 100),
  Duration spawnCap = const Duration(seconds: 2),
  LinkMatchHandle? handle,
  LinkSpawner spawner = spawnLinkIsolate,
}) async {
  final results = ReceivePort();
  final exit = ReceivePort();
  final errors = ReceivePort();
  final done = Completer<String>();
  Timer? timer;
  Isolate? isolate;
  var ready = false;

  void finish(String outcome) {
    if (!done.isCompleted) done.complete(outcome);
  }

  results.listen((Object? m) {
    if (m == _readyMessage && !ready) {
      ready = true;
      timer?.cancel();
      timer = Timer(bound, () => finish('timeout'));
    } else if (m is bool) {
      finish(m ? 'match' : 'no-match');
    } else {
      finish('error');
    }
  });
  // The isolate ending without an answer, or throwing, is an error.
  exit.listen((_) => finish('error'));
  errors.listen((_) => finish('error'));
  timer = Timer(spawnCap, () => finish('spawn-timeout'));
  handle?._onCancel = () => finish('cancelled');
  if (handle?.cancelled ?? false) finish('cancelled');
  if (done.isCompleted) {
    // Already cancelled: no isolate is started.
    timer?.cancel();
    results.close();
    exit.close();
    errors.close();
    _log.fine('cancelled');
    return false;
  }

  // A cap or cancel before the spawn completes: the isolate that then
  // appears is killed at once.
  final spawned =
      _spawn(
        spawner,
        results.sendPort,
        pattern,
        input,
        exit.sendPort,
        errors.sendPort,
      ).then((i) {
        isolate = i;
        if (i != null && done.isCompleted) i.kill(priority: Isolate.immediate);
        if (i == null) finish('error');
      });

  String outcome;
  try {
    outcome = await done.future;
  } finally {
    timer?.cancel();
    handle?._onCancel = null;
    isolate?.kill(priority: Isolate.immediate);
    results.close();
    exit.close();
    errors.close();
  }
  // A spawn still pending is killed by its own callback when it completes.
  unawaited(spawned);
  _log.fine(outcome);
  return outcome == 'match';
}

Future<Isolate?> _spawn(
  LinkSpawner spawner,
  SendPort send,
  String pattern,
  String input,
  SendPort onExit,
  SendPort onError,
) async {
  try {
    return await spawner(send, pattern, input, onExit, onError);
  } on Object {
    return null;
  }
}
