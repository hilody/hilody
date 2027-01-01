import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:hilody/src/plugins/data/run/fetch_handler.dart';
import 'package:hilody/src/plugins/data/run/plugin_limiter.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/run/plugin_engine.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../data/install_test_support.dart';
import '../domain/plugin_test_support.dart';
import 'support/fake_plugin_engine.dart';
import 'support/runner_support.dart';

EngineFetchRequest _fetchReq(
  String url, {
  String? installId,
  String method = 'GET',
  int deadlineMs = 5000,
}) => EngineFetchRequest(
  installId: installId ?? demoPluginId,
  method: method,
  url: url,
  headers: const [],
  body: Uint8List(0),
  deadlineMs: deadlineMs,
  maxSends: 10,
);

/// Controlled [PluginHttpClient] that invokes [onSending] when a request
/// actually goes out, and optionally stalls or returns a custom response.
class _ControlledHttpClient extends PluginHttpClient {
  _ControlledHttpClient([this._responder]);

  final Future<Result<PluginHttpResponse, PluginHttpFailure>> Function(
    PluginHttpRequest request,
    CancelToken? cancel,
    void Function()? onSending,
  )?
  _responder;

  final sentUrls = <Uri>[];

  @override
  Future<Result<PluginHttpResponse, PluginHttpFailure>> send(
    PluginHttpRequest request, {
    required Duration deadline,
    CancelToken? cancel,
    void Function()? onSending,
  }) async {
    if (_responder != null) {
      return _responder(request, cancel, () {
        sentUrls.add(request.url);
        onSending?.call();
      });
    }
    sentUrls.add(request.url);
    onSending?.call();
    return Ok(
      PluginHttpResponse(status: 200, headers: const [], body: Uint8List(0)),
    );
  }
}

void main() {
  late InstallHarness h;
  late RunnerHarness r;

  Future<void> start({
    FakePluginEngine? engine,
    PluginFetchHandler? fetchHandler,
    Map<String, Object?>? manifest,
    Map<String, Object> extra = const {},
    Duration spacing = Duration.zero,
  }) async {
    h = InstallHarness();
    r = RunnerHarness(
      h,
      engine: engine,
      fetchHandler: fetchHandler,
      spacing: spacing,
      grace: const Duration(milliseconds: 50),
    );
    await r.install(manifest: manifest, extra: extra);
  }

  tearDown(() async {
    r.dispose();
    await h.dispose();
  });

  HttpPluginFetchHandler httpHandler({
    _ControlledHttpClient? http,
    PluginLimiter? limiter,
  }) => HttpPluginFetchHandler(
    http: http ?? _ControlledHttpClient(),
    limiter: limiter ?? PluginLimiter(spacing: Duration.zero),
  );

  test(
    'RunOk.contactedHosts records only actually sent hosts in first-seen order',
    () async {
      final manifest = withMeta(
        (m) => m['hosts'] = ['api.example.com', 'cdn.example.com'],
      );
      final engine = FakePluginEngine((_, fetch) async {
        await fetch(_fetchReq('https://API.Example.com/search'));
        await fetch(_fetchReq('ftp://blocked.evil.org/steal'));
        await fetch(_fetchReq('https://cdn.example.com/img'));
        await fetch(_fetchReq('https://api.example.com/next'));
        await fetch(_fetchReq('not a url'));
        await fetch(_fetchReq('https://api.example.com/bad', method: 'DELETE'));
        return FakePluginEngine.okResult();
      });
      await start(
        engine: engine,
        fetchHandler: httpHandler(),
        manifest: manifest,
      );
      final outcome = await r.runner.run(runRequest());
      expect(outcome, isA<RunOk>());
      expect(outcome.contactedHosts, ['api.example.com', 'cdn.example.com']);
      expect(outcome.hostsMore, isFalse);
    },
  );

  test('refused pre-send requests (spacing expired, bad method, blocked host) are absent from contactedHosts', () async {
    final manifest = withMeta(
      (m) => m['hosts'] = ['api.example.com', 'spaced.example.com'],
    );
    final limiter = PluginLimiter(spacing: const Duration(seconds: 2));
    // First fetch consumes the spacing slot; second fetch has deadline shorter
    // than spacing wait so judgeFetch refuses it before transport.
    final engine = FakePluginEngine((_, fetch) async {
      final first = await fetch(_fetchReq('https://api.example.com/first'));
      expect(first.outcome, EngineFetchOutcome.ok);
      final spaced = await fetch(
        _fetchReq('https://spaced.example.com/second', deadlineMs: 1500),
      );
      expect(spaced.outcome, EngineFetchOutcome.network);
      final badMethod = await fetch(
        _fetchReq('https://spaced.example.com/bad', method: 'DELETE'),
      );
      expect(badMethod.outcome, EngineFetchOutcome.invalidRequest);
      return FakePluginEngine.okResult();
    });
    final http = _ControlledHttpClient();
    await start(
      engine: engine,
      fetchHandler: httpHandler(http: http, limiter: limiter),
      manifest: manifest,
    );
    final outcome = await r.runner.run(runRequest());
    expect(outcome, isA<RunOk>());
    expect(outcome.contactedHosts, ['api.example.com']);
    expect(outcome.contactedHosts, isNot(contains('spaced.example.com')));
    expect(http.sentUrls.map((u) => u.host), ['api.example.com']);
  });

  test('in-flight fetch that never completes is still recorded on cancel and on outer deadline', () async {
    final manifest = withMeta((m) => m['hosts'] = ['slow.example.com']);

    // 1. Mid-fetch cancel
    final sentForCancel = Completer<void>();
    final httpCancel = _ControlledHttpClient((req, cancel, onSending) {
      onSending?.call();
      if (!sentForCancel.isCompleted) sentForCancel.complete();
      final stuck = Completer<Result<PluginHttpResponse, PluginHttpFailure>>();
      cancel?.listen(() {
        if (!stuck.isCompleted) {
          stuck.complete(const Err(PluginHttpFailure.cancelled));
        }
      });
      return stuck.future;
    });
    final engineCancel = FakePluginEngine((req, fetch) async {
      await fetch(_fetchReq('https://slow.example.com/hang'));
      return engineCancelResult(req.job);
    });
    await start(
      engine: engineCancel,
      fetchHandler: httpHandler(http: httpCancel),
      manifest: manifest,
    );
    final cancel = RunCancel();
    final pending = r.runner.run(runRequest(), cancel: cancel);
    await sentForCancel.future;
    cancel.cancel();
    final cancelled = await pending;
    expect(cancelled, isA<RunCancelled>());
    expect(cancelled.contactedHosts, ['slow.example.com']);
    expect(cancelled.hostsMore, isFalse);

    r.dispose();
    await h.dispose();

    // 2. Outer deadline fires while fetch is still in flight (never completes)
    final sentForDeadline = Completer<void>();
    final httpDeadline = _ControlledHttpClient((req, cancel, onSending) {
      onSending?.call();
      if (!sentForDeadline.isCompleted) sentForDeadline.complete();
      return Completer<Result<PluginHttpResponse, PluginHttpFailure>>().future;
    });
    final engineDeadline = FakePluginEngine((req, fetch) async {
      await fetch(_fetchReq('https://slow.example.com/forever'));
      return FakePluginEngine.okResult();
    });
    await start(
      engine: engineDeadline,
      fetchHandler: httpHandler(http: httpDeadline),
      manifest: manifest,
    );
    final timedOut = await r.runner.run(
      runRequest(timeout: const Duration(milliseconds: 20)),
    );
    expect((timedOut as RunFailed).reason, RunFailReason.timeout);
    expect(timedOut.contactedHosts, ['slow.example.com']);
    expect(timedOut.hostsMore, isFalse);
  });

  /// Installs the demo plugin with the settings [values], each a text input
  /// (an `url` one for a value that is a URL).
  Future<void> startWith(
    Map<String, String> values, {
    required FakePluginEngine engine,
    PluginFetchHandler? fetchHandler,
  }) async {
    await start(
      engine: engine,
      fetchHandler: fetchHandler ?? httpHandler(),
      manifest: withConfig({
        for (final e in values.entries)
          e.key: {
            'title': e.key,
            'mode': 'input',
            'format': e.value.startsWith('https://') ? 'url' : 'text',
          },
      }),
    );
    for (final e in values.entries) {
      await h.actions.configWrites.setValue(demoPluginId, e.key, e.value);
    }
  }

  FakePluginEngine fetching(List<String> urls, {String? storageJson}) =>
      FakePluginEngine((_, fetch) async {
        for (final url in urls) {
          await fetch(_fetchReq(url));
        }
        return EngineResult(
          status: EngineStatus.ok,
          outputJson: '[]',
          storageJson: storageJson,
        );
      });

  test('full hosts are reported with the saved values hidden', () async {
    final engine = fetching(const [
      'https://MyTenant99.example.com/search',
      'https://api.example.com/v1',
      'https://my.selfhost.org:8443/api/q',
    ]);
    await startWith({
      'tenant': 'MyTenant99',
      'server': 'https://my.selfhost.org:8443/api',
    }, engine: engine);
    final outcome = await r.runner.run(runRequest());
    expect(outcome.contactedHosts, [
      '***.example.com',
      'api.example.com',
      '***',
    ]);
    expect(outcome.hostsMore, isFalse);
  });

  test('a typed search word stays in the reported name', () async {
    await start(
      engine: fetching(const ['https://music.youtube.com/search']),
      fetchHandler: httpHandler(),
    );
    final outcome = await r.runner.run(
      runRequest(input: {'query': 'youtube'}, logInput: false),
    );
    expect(outcome.contactedHosts, ['music.youtube.com']);
  });

  test('a saved value is hidden even when it was also typed', () async {
    await startWith({
      'tenant': 'youtube',
    }, engine: fetching(const ['https://music.youtube.com/search']));
    final outcome = await r.runner.run(
      runRequest(input: {'query': 'youtube'}, logInput: false),
    );
    expect(outcome.contactedHosts, ['music.***.com']);
  });

  test('a value the run itself stored is hidden too', () async {
    final engine = fetching(const [
      'https://fresh-session-1234.example.com/a',
    ], storageJson: '{"session":"Fresh-Session-1234"}');
    await start(engine: engine, fetchHandler: httpHandler());
    final outcome = await r.runner.run(runRequest());
    expect(outcome.contactedHosts, ['***.example.com']);
  });

  test('a token the run stored inside JSON text is hidden too', () async {
    final engine = fetching(const [
      'https://fresh-session-1234.example.com/a',
    ], storageJson: r'{"s":"{\"token\":\"Fresh-Session-1234\"}"}');
    await start(engine: engine, fetchHandler: httpHandler());
    final outcome = await r.runner.run(runRequest());
    expect(outcome.contactedHosts, ['***.example.com']);
  });

  test('hosts that read the same once hidden are reported once', () async {
    final engine = fetching(const [
      'https://first-tenant.example.com/a',
      'https://second-tenant.example.com/a',
    ]);
    await startWith({
      'a': 'first-tenant',
      'b': 'second-tenant',
    }, engine: engine);
    final outcome = await r.runner.run(runRequest());
    expect(outcome.contactedHosts, ['***.example.com']);
    expect(outcome.hostsMore, isFalse);
  });

  test('after mask overflow no host is named, only that some were', () async {
    var send = true;
    final handler = RecordingFetchHandler((req, ctx) async {
      ctx.addMask([for (var i = 0; i < 300; i++) 'secret-value-$i']);
      if (send) ctx.recordContactedHost('a.example.com');
      return EngineFetchResponse.failure(EngineFetchOutcome.network);
    });
    await start(
      engine: fetching(const ['https://a.example.com/a']),
      fetchHandler: handler,
    );
    final sent = await r.runner.run(runRequest());
    expect(sent.contactedHosts, isEmpty);
    expect(sent.hostsMore, isTrue);

    send = false;
    final none = await r.runner.run(runRequest());
    expect(none.hostsMore, isFalse);
  });

  test(
    'a saved URL that does not decode hides the hosts, not the run',
    () async {
      await startWith({
        'server': 'https://my.selfhost.org/api?a=%FF',
      }, engine: fetching(const ['https://my.selfhost.org/api']));
      final outcome = await r.runner.run(runRequest());
      expect(outcome, isA<RunOk>());
      expect(outcome.contactedHosts, isEmpty);
      expect(outcome.hostsMore, isTrue);
    },
  );

  test('a host the manifest does not declare is reported by name', () async {
    final engine = FakePluginEngine((_, fetch) async {
      await fetch(_fetchReq('https://Other.Example.org/a'));
      await fetch(_fetchReq('http://192.168.1.20:4533/rest'));
      await fetch(_fetchReq('https://other.example.org./b'));
      return FakePluginEngine.okResult();
    });
    await start(engine: engine, fetchHandler: httpHandler());
    final outcome = await r.runner.run(runRequest());
    expect(outcome.contactedHosts, ['other.example.org', '192.168.1.20']);
  });

  test('contactedHosts uses its own distinct-host cap with hostsMore', () async {
    const cap = JobContext.maxContactedHosts;
    final hosts = [for (var i = 0; i < cap + 2; i++) 'h$i.example.com'];
    var distinctCount = cap;
    var repeatLast = 0;
    final engine = FakePluginEngine((_, fetch) async {
      for (var i = 0; i < distinctCount; i++) {
        await fetch(_fetchReq('https://${hosts[i]}/a'));
      }
      for (var i = 0; i < repeatLast; i++) {
        await fetch(_fetchReq('https://${hosts[0]}/repeat/$i'));
      }
      return FakePluginEngine.okResult();
    });
    await start(engine: engine, fetchHandler: httpHandler());

    // At cap with >100 total requests to the same hosts: hostsMore stays false.
    repeatLast = 105;
    final atCap = await r.runner.run(runRequest());
    expect(atCap, isA<RunOk>());
    expect(atCap.contactedHosts, hasLength(cap));
    expect(atCap.hostsMore, isFalse);

    // One more distinct host past cap: hostsMore flips true and list stays capped.
    distinctCount = cap + 1;
    repeatLast = 0;
    final overCap = await r.runner.run(runRequest());
    expect(overCap, isA<RunOk>());
    expect(overCap.contactedHosts, hasLength(cap));
    expect(overCap.contactedHosts, isNot(contains(hosts[cap])));
    expect(overCap.hostsMore, isTrue);
  });

  test(
    'pre-dispatch outcomes have empty contactedHosts and hostsMore false',
    () async {
      await start(
        fetchHandler: httpHandler(),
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

EngineResult engineCancelResult(int job) =>
    const EngineResult(status: EngineStatus.cancelled);
