import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/install_view.dart';
import 'package:kanaru/src/online/data/proxy/stream_resolve.dart';
import 'package:kanaru/src/online/data/run/streaming_run_client.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/plugins/data/run/run_cancel.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../../lyrics/support/fake_plugin_runner.dart';
import '../../playback/support/manual_open_clock.dart';
import '../../support/async_settle.dart';

const _id = 'inst';

InstallView _view(List<String> hosts) => InstallView(
  installId: _id,
  name: 'Audius',
  installedAt: 1,
  account: null,
  manifestHosts: hosts.toSet(),
  consentedHosts: hosts.toSet(),
);

void main() {
  late FakePluginRunner runner;
  late StreamingRunClient client;
  late ManualOpenClock clock;
  late RunCancel cancel;

  setUp(() {
    runner = FakePluginRunner();
    client = StreamingRunClient(runner, run: <R>(f) async => f());
    clock = ManualOpenClock();
    cancel = RunCancel();
  });

  Future<ResolveResult> resolve(
    List<String> hosts, {
    Duration deadline = const Duration(seconds: 26),
  }) => resolveStream(
    client,
    _view(hosts),
    'item',
    cancel: cancel,
    deadline: deadline,
    clock: clock,
  );

  RemoteFailure failure(ResolveResult r) => (r as ResolveFailed).failure;

  String fixture(String name) =>
      File('test/online/fixtures/$name/stream.json').readAsStringSync();

  test('an allowed answer resolves', () async {
    runner.answer(_id, 'stream', RunOk(fixture('audius')));
    final r = await resolve(['creatornode.audius.co']);
    expect((r as ResolvedStream).answer.url.host, 'creatornode.audius.co');
  });

  test('an undeclared host is blocked-host', () async {
    runner.answer(_id, 'stream', RunOk(fixture('audius')));
    final f = failure(await resolve(['other.example.com']));
    expect(f.kind, RemoteFailureKind.track);
    expect(f.code, 'blocked-host');
    expect(f.installId, _id);
    expect(f.sourceName, 'Audius');
  });

  test('a webm answer is allowed, a transport stream is unsupported', () async {
    runner.answer(_id, 'stream', RunOk(fixture('youtube')));
    expect(
      await resolve(['rr1---sn-fixture.googlevideo.com']),
      isA<ResolvedStream>(),
    );
    runner.answer(
      _id,
      'stream',
      RunOk(
        jsonEncode({
          'url': 'https://cdn.example.com/a.ts',
          'mimeType': 'video/mp2t',
        }),
      ),
    );
    expect(
      failure(await resolve(['cdn.example.com'])).code,
      'format-unsupported',
    );
  });

  test('a plugin timeout is busy', () async {
    runner.answer(_id, 'stream', const RunFailed(RunFailReason.timeout));
    expect(
      failure(await resolve(['a.example.com'])).kind,
      RemoteFailureKind.busy,
    );
  });

  test('auth is authRequired', () async {
    runner.answer(_id, 'stream', const RunScriptError(RunErrorKind.auth, 'no'));
    expect(
      failure(await resolve(['a.example.com'])).kind,
      RemoteFailureKind.authRequired,
    );
  });

  test('a 429 is rateLimited with until', () async {
    runner.answer(
      _id,
      'stream',
      const RunScriptError(
        RunErrorKind.rateLimited,
        'slow',
        retryAfter: Duration(seconds: 30),
      ),
    );
    final f = failure(await resolve(['a.example.com']));
    expect(f.kind, RemoteFailureKind.rateLimited);
    expect(f.until, clock.now().add(const Duration(seconds: 30)));
  });

  test('a network failure is offline', () async {
    runner.answer(
      _id,
      'stream',
      const RunScriptError(
        RunErrorKind.network,
        'down',
        fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
      ),
    );
    expect(
      failure(await resolve(['a.example.com'])).kind,
      RemoteFailureKind.offline,
    );
  });

  test('the deadline cancels the run and is busy timeout', () async {
    runner.blockUntilCancelled(_id, 'stream');
    final pending = resolve([
      'a.example.com',
    ], deadline: const Duration(seconds: 5));
    await until(
      () => runner.callsOf(_id, 'stream') == 1 && clock.pendingTimers > 0,
      what: 'the run to start under its deadline timer',
    );
    clock.advance(const Duration(seconds: 5));
    final f = failure(await pending);
    expect(f.kind, RemoteFailureKind.busy);
    expect(f.code, 'timeout');
    expect(runner.cancelled, hasLength(1));
    expect(clock.pendingTimers, 0);
  });

  test('a caller cancel is abandoned and records nothing', () async {
    runner.blockUntilCancelled(_id, 'stream');
    final pending = resolve(['a.example.com']);
    await until(
      () => runner.callsOf(_id, 'stream') == 1,
      what: 'the run to start',
    );
    cancel.cancel();
    expect(await pending, isA<ResolveAbandoned>());
    expect(clock.pendingTimers, 0);
  });
}
