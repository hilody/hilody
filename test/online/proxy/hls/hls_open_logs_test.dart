import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../../playback/support/manual_open_clock.dart';
import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/hls_rig.dart';

/// What an open that fails leaves in the log: the kind and the time, never a
/// URL, host or token (`RigLogs` checks those at teardown).
void main() {
  late HlsRig rig;
  final logs = RigLogs();
  setUp(logs.start);
  tearDown(() async {
    await rig.close();
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  const hlsMime = 'application/vnd.apple.mpegurl';

  test('a slow resolve then a playlist that never answers ends at the '
      'deadline and says so', () async {
    // The open deadline runs on the manual clock: the call's timer and the
    // playlist fetch's own timeout would otherwise end at the same real
    // instant, and which of the two answered (only the first leaves the line
    // under test) would depend on the load. The fetch's own timeout is real
    // time and a minute away, so only the call's timer can end the open.
    rig = await HlsRig.start(
      clock: ManualOpenClock(),
      limits: const ProxyLimits(
        gateReuse: Duration.zero,
        stall: Duration(seconds: 5),
        demandBudget: Duration(seconds: 5),
        chunkHeadDeadline: Duration(seconds: 5),
        openDeadline: Duration(seconds: 60),
      ),
    );
    final resolving = Completer<void>();
    var resolveStarted = false;
    rig.w.runner.on(rig.w.installId, 'music.stream', (_, _) async {
      resolveStarted = true;
      // A slow resolve (plugin stream call) before the playlist that never
      // answers; the test says how long it took.
      await resolving.future;
      return RunOk(
        jsonEncode({
          'url': 'https://stream.example.test/media.m3u8',
          'mimeType': hlsMime,
        }),
      );
    });
    rig.up.holds['/media.m3u8'] = Completer<void>();
    final u = rig.url();
    final opening = rig.w.open(u);
    await until(() => resolveStarted, what: 'the resolve started');
    rig.w.manual.advance(const Duration(milliseconds: 300));
    resolving.complete();
    await until(
      () => rig.up.hits('/media.m3u8') > 0,
      what: 'the playlist request is held',
    );
    bool deadlineLine(String m) =>
        RegExp(r'^open deadline passed after \d+ ms').hasMatch(m);
    expect(logs.messages.where(deadlineLine), isEmpty);
    rig.w.manual.advance(const Duration(milliseconds: 59700));
    expect(await opening, isNull);
    final f = rig.w.failureOf(u)!;
    expect(f.kind, RemoteFailureKind.busy);
    expect(f.code, 'timeout');
    final deadline = logs.messages.where(deadlineLine);
    expect(deadline, hasLength(1), reason: 'the deadline left no line');
    final ms = int.parse(
      RegExp(r'after (\d+) ms').firstMatch(deadline.single)!.group(1)!,
    );
    expect(ms, 60000);
    rig.up.holds['/media.m3u8']!.complete();
  });

  test(
    'a name that does not resolve fails at once and logs its kind',
    () async {
      rig = await HlsRig.start();
      rig.w.scriptStream(
        url: 'https://missing.example.test/media.m3u8',
        mime: hlsMime,
      );
      final clock = Stopwatch()..start();
      final u = rig.url();
      expect(await rig.w.open(u), isNull);
      expect(clock.elapsed, lessThan(const Duration(seconds: 3)));
      expect(rig.w.failureOf(u)?.kind, RemoteFailureKind.offline);
      expect(
        logs.messages.where(
          (m) => RegExp(r'failed offline unreachable after \d+ ms').hasMatch(m),
        ),
        isNotEmpty,
        reason: 'the failure kind was not logged: ${logs.messages}',
      );
    },
  );
}
