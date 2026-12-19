import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/data/run/fetch_judgement.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/run/plugin_engine.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../data/install_test_support.dart';
import '../domain/plugin_test_support.dart';
import 'support/fake_plugin_engine.dart';
import 'support/runner_support.dart';

EngineFetchRequest _fetchReq(String url) => EngineFetchRequest(
  installId: demoPluginId,
  method: 'GET',
  url: url,
  headers: const [],
  body: Uint8List(0),
  deadlineMs: 5000,
  maxSends: 10,
);

void main() {
  late InstallHarness h;
  late RunnerHarness r;

  Future<void> start({
    FakePluginEngine? engine,
    RecordingFetchHandler? handler,
    Map<String, Object?>? manifest,
  }) async {
    h = InstallHarness();
    r = RunnerHarness(
      h,
      engine: engine,
      handler: handler,
      grace: const Duration(milliseconds: 50),
    );
    await r.install(manifest: manifest);
  }

  tearDown(() async {
    r.dispose();
    await h.dispose();
  });

  RecordingFetchHandler recordingHandler({
    Set<String> blockedUrls = const {},
  }) => RecordingFetchHandler((req, ctx) async {
    final blocked = blockedUrls.contains(req.url);
    final outcome = blocked
        ? EngineFetchOutcome.blockedHost
        : EngineFetchOutcome.ok;
    recordFetch(req, ctx, outcome, blocked ? null : 200, 1);
    return blocked
        ? EngineFetchResponse.failure(EngineFetchOutcome.blockedHost)
        : EngineFetchResponse(
            outcome: EngineFetchOutcome.ok,
            status: 200,
            body: Uint8List(0),
          );
  });

  test('RunOk.contactedHosts returns distinct non-blocked hosts and excludes blocked and invalid URLs', () async {
    final engine = FakePluginEngine((_, fetch) async {
      await fetch(_fetchReq('https://API.Example.com/search'));
      await fetch(_fetchReq('https://blocked.evil.test/steal'));
      await fetch(_fetchReq('https://cdn.example.com/img'));
      await fetch(_fetchReq('https://api.example.com/next'));
      await fetch(_fetchReq('not a url'));
      return FakePluginEngine.okResult();
    });
    await start(
      engine: engine,
      handler: recordingHandler(
        blockedUrls: const {'https://blocked.evil.test/steal'},
      ),
    );
    final outcome = await r.runner.run(runRequest());
    expect(outcome, isA<RunOk>());
    expect(outcome.contactedHosts, ['api.example.com', 'cdn.example.com']);
    expect(outcome.hostsMore, isFalse);
  });

  test('failure outcomes (RunScriptError, RunFailed, outer timeout, RunCancelled) carry contactedHosts', () async {
    final handler = recordingHandler(
      blockedUrls: const {'https://blocked.example.test/x'},
    );
    final engine = FakePluginEngine();
    await start(engine: engine, handler: handler);

    // 1. RunScriptError
    engine.script = (_, fetch) async {
      await fetch(_fetchReq('https://api.example.com/a'));
      await fetch(_fetchReq('https://blocked.example.test/x'));
      return const EngineResult(
        status: EngineStatus.scriptError,
        errorKind: EngineErrorKind.server,
        errorMessage: 'boom',
      );
    };
    final scriptErr = await r.runner.run(runRequest());
    expect(scriptErr, isA<RunScriptError>());
    expect(scriptErr.contactedHosts, ['api.example.com']);
    expect(scriptErr.hostsMore, isFalse);

    // 2. Engine RunFailed (memory)
    engine.script = (_, fetch) async {
      await fetch(_fetchReq('https://mem.example.com/a'));
      return const EngineResult(status: EngineStatus.memory);
    };
    final memFail = await r.runner.run(runRequest());
    expect(memFail, isA<RunFailed>());
    expect(memFail.contactedHosts, ['mem.example.com']);
    expect(memFail.hostsMore, isFalse);

    // 3. Outer deadline timeout (result == null path in PluginRunner)
    engine.script = (req, fetch) async {
      await fetch(_fetchReq('https://slow.example.com/a'));
      return Completer<EngineResult>().future;
    };
    final timedOut = await r.runner.run(
      runRequest(timeout: const Duration(milliseconds: 20)),
    );
    expect((timedOut as RunFailed).reason, RunFailReason.timeout);
    expect(timedOut.contactedHosts, ['slow.example.com']);
    expect(timedOut.hostsMore, isFalse);

    // 4. Mid-run RunCancelled
    final fetched = Completer<void>();
    engine.script = (req, fetch) async {
      await fetch(_fetchReq('https://cancel.example.com/a'));
      fetched.complete();
      return engine.untilCancelled(req.job);
    };
    final cancel = RunCancel();
    final pending = r.runner.run(runRequest(), cancel: cancel);
    await fetched.future;
    cancel.cancel();
    final cancelled = await pending;
    expect(cancelled, isA<RunCancelled>());
    expect(cancelled.contactedHosts, ['cancel.example.com']);
    expect(cancelled.hostsMore, isFalse);
  });

  test('hostsMore is false at 100 requests and true once the 101st request is capped', () async {
    var count = 100;
    final engine = FakePluginEngine((_, fetch) async {
      for (var i = 0; i < count; i++) {
        await fetch(_fetchReq('https://h${i % 3}.example.com/$i'));
      }
      return FakePluginEngine.okResult();
    });
    await start(engine: engine, handler: recordingHandler());

    final atCap = await r.runner.run(runRequest());
    expect(atCap, isA<RunOk>());
    expect(atCap.contactedHosts, [
      'h0.example.com',
      'h1.example.com',
      'h2.example.com',
    ]);
    expect(atCap.hostsMore, isFalse);

    count = 101;
    final overCap = await r.runner.run(runRequest());
    expect(overCap, isA<RunOk>());
    expect(overCap.contactedHosts, [
      'h0.example.com',
      'h1.example.com',
      'h2.example.com',
    ]);
    expect(overCap.hostsMore, isTrue);
  });

  test(
    'pre-dispatch outcomes have empty contactedHosts and hostsMore false',
    () async {
      await start(
        manifest: withConfig({
          'key': {
            'title': 'Key',
            'mode': 'input',
            'format': 'text',
            'required': true,
          },
        }),
      );
      final needsConfig = await r.runner.run(runRequest());
      expect(needsConfig, isA<RunNeedsConfig>());
      expect(needsConfig.contactedHosts, isEmpty);
      expect(needsConfig.hostsMore, isFalse);

      final preCancelled = await r.runner.run(
        runRequest(),
        cancel: RunCancel()..cancel(),
      );
      expect(preCancelled, isA<RunCancelled>());
      expect(preCancelled.contactedHosts, isEmpty);
      expect(preCancelled.hostsMore, isFalse);
    },
  );
}
