import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

import 'log_capture.dart';
import 'proxy_rig.dart';

/// A refusal: the status, no body and no CORS header.
void expectRefusal(RigAnswer a, int status) {
  expect(a.status, status);
  expect(a.body, isEmpty);
  expect(a.hasHeaderStartingWith('access-control-'), isFalse);
}

/// Opens [item] the way the engine does and returns its proxy URL.
Future<Uri> openedUrl(ProxyRig rig, {String item = 'song-1'}) async {
  final u = rig.url(item: item);
  expect(await rig.w.open(u), isNotNull);
  return u;
}

/// The log lines of one test. [start] in `setUp`; [stopAndCheck] in
/// `tearDown`, after the rig is closed, finds any token, host or query.
class RigLogs {
  final records = <LogRecord>[];
  StreamSubscription<LogRecord>? _sub;

  List<String> get messages => [for (final r in records) r.message];

  void start() {
    records.clear();
    Logger.root.level = Level.ALL;
    _sub = Logger.root.onRecord.listen(records.add);
  }

  Future<void> stopAndCheck(ProxyRig rig) async {
    await _sub?.cancel();
    final lines = [for (final r in records) '${r.message} ${r.error ?? ''}'];
    await rig.close();
    _expectClean(lines, rig.w.token.value);
  }

  /// For tests without a rig: [token] is the world's token.
  Future<void> stopAndCheckToken(String token) async {
    await _sub?.cancel();
    _expectClean([
      for (final r in records) '${r.message} ${r.error ?? ''}',
    ], token);
  }

  void _expectClean(List<String> lines, String token) {
    expectNoSecrets(
      lines,
      tokens: [token],
      hosts: ['example.test'],
      headerValues: ['?'],
    );
  }
}
