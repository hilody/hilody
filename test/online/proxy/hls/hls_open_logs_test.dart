import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/proxy_limits.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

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
    rig = await HlsRig.start(
      limits: const ProxyLimits(
        gateReuse: Duration.zero,
        stall: Duration(seconds: 5),
        demandBudget: Duration(seconds: 5),
        chunkHeadDeadline: Duration(seconds: 5),
        openDeadline: Duration(seconds: 1),
      ),
    );
    rig.w.runner.on(rig.w.installId, 'stream', (_, _) async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return RunOk(
        jsonEncode({
          'url': 'https://stream.example.test/media.m3u8',
          'mimeType': hlsMime,
        }),
      );
    });
    rig.up.holds['/media.m3u8'] = Completer<void>();
    final u = rig.url();
    expect(await rig.w.open(u), isNull);
    final f = rig.w.failureOf(u)!;
    expect(f.kind, RemoteFailureKind.busy);
    expect(f.code, 'timeout');
    final deadline = logs.messages.where(
      (m) => RegExp(r'^open deadline passed after \d+ ms').hasMatch(m),
    );
    expect(deadline, hasLength(1), reason: 'the deadline left no line');
    final ms = int.parse(
      RegExp(r'after (\d+) ms').firstMatch(deadline.single)!.group(1)!,
    );
    expect(ms, greaterThanOrEqualTo(900));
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
          (m) => RegExp(r'failed offline after \d+ ms').hasMatch(m),
        ),
        isNotEmpty,
        reason: 'the failure kind was not logged: ${logs.messages}',
      );
    },
  );
}
