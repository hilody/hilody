import 'dart:async';

import 'package:kanaru/src/plugins/domain/net/cancel_token.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';
import 'package:kanaru/src/plugins/domain/run/source_lyrics_port.dart';

import 'fake_plugin_runner.dart' show lyricsAnswer;

/// One call of the port.
typedef SourceLyricsCall = ({String installId, String itemId, String? account});

/// A `SourceLyricsPort` the test scripts per install: every call is recorded;
/// the answer comes from [on] (default: no lyrics for the item). A call that
/// never ends by itself ends when the caller cancels it.
class FakeSourceLyrics implements SourceLyricsPort {
  final calls = <SourceLyricsCall>[];

  final _inFlight = <String, int>{};

  /// The most runs of one item that went at the same time (per install and
  /// item): one run per item is the rule.
  int maxInFlightPerItem = 0;

  /// Calls whose token fired while they waited.
  int cancelled = 0;
  final _handlers = <String, FutureOr<RunOutcome> Function(String itemId)>{};

  int callsOf(String installId) =>
      calls.where((c) => c.installId == installId).length;

  /// Answers every run of [installId] with what [handler] returns.
  void on(
    String installId,
    FutureOr<RunOutcome> Function(String itemId) handler,
  ) => _handlers[installId] = handler;

  /// Answers every run of [installId] with [outcome].
  void answer(String installId, RunOutcome outcome) =>
      on(installId, (_) => outcome);

  /// Answers with synced lyrics [text].
  void answerLyrics(String installId, String text) =>
      answer(installId, lyricsAnswer(synced: text));

  /// Answers "no lyrics".
  void answerNone(String installId) => answer(installId, lyricsAnswer());

  /// A run that ends only when the caller cancels it, or when [release] runs.
  Completer<RunOutcome> block(String installId) {
    final gate = Completer<RunOutcome>();
    on(installId, (_) => gate.future);
    return gate;
  }

  @override
  Future<RunOutcome> run(
    String installId,
    String itemId, {
    String? account,
    CancelToken? cancel,
  }) async {
    calls.add((installId: installId, itemId: itemId, account: account));
    final flightKey = '$installId|$itemId';
    final inFlight = (_inFlight[flightKey] ?? 0) + 1;
    _inFlight[flightKey] = inFlight;
    if (inFlight > maxInFlightPerItem) maxInFlightPerItem = inFlight;
    try {
      return await _run(installId, itemId, account, cancel);
    } finally {
      _inFlight[flightKey] = _inFlight[flightKey]! - 1;
    }
  }

  Future<RunOutcome> _run(
    String installId,
    String itemId,
    String? account,
    CancelToken? cancel,
  ) async {
    final handler = _handlers[installId];
    if (handler == null) return lyricsAnswer();
    final done = Completer<RunOutcome>();
    final stop = cancel?.listen(() {
      if (!done.isCompleted) {
        cancelled++;
        done.complete(const RunCancelled(RunCancelReason.caller));
      }
    });
    unawaited(
      Future.sync(() => handler(itemId)).then((outcome) {
        if (!done.isCompleted) done.complete(outcome);
      }),
    );
    final outcome = await done.future;
    stop?.call();
    return outcome;
  }
}
