import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:hilody/src/plugins/data/run/fetch_handler.dart';
import 'package:hilody/src/plugins/data/run/plugin_limiter.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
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

  test('wildcard manifest host reports only pattern on success and failure; exact and user-saved hosts stay as is', () async {
    final streamId = fileInstallId('YouTube', null);
    final manifest =
        streamingManifest(hosts: const ['api.example.com', '*.example.com'])
          ..['config'] = {
            'apiKey': {'title': 'API key', 'mode': 'input', 'format': 'text'},
            'serverUrl': {'title': 'Server', 'mode': 'input', 'format': 'url'},
          };
    const secret = 'tenantsecret99';

    final engine = FakePluginEngine();
    await start(
      engine: engine,
      fetchHandler: httpHandler(),
      manifest: manifest,
      extra: const {'src/stream.js': 'function execute(id) { return id; }'},
    );
    await h.config.setValue(streamId, 'apiKey', secret);
    await h.config.setValue(
      streamId,
      'serverUrl',
      'https://my.selfhost.org:8443/api',
    );

    // 1. Success: wildcard subdomain containing config secret -> only pattern
    engine.script = (_, fetch) async {
      await fetch(
        _fetchReq('https://$secret.example.com/search', installId: streamId),
      );
      await fetch(_fetchReq('https://api.example.com/v1', installId: streamId));
      await fetch(
        _fetchReq('https://my.selfhost.org:8443/api/q', installId: streamId),
      );
      return FakePluginEngine.okResult();
    };
    final ok = await r.runner.run(runRequest(installId: streamId));
    expect(ok, isA<RunOk>());
    expect(ok.contactedHosts, [
      '*.example.com',
      'api.example.com',
      'my.selfhost.org',
    ]);
    expect(ok.contactedHosts.join(','), isNot(contains(secret)));

    // 2. Failure (RunScriptError): still only pattern, never the secret
    engine.script = (_, fetch) async {
      await fetch(
        _fetchReq('https://$secret.example.com/fail', installId: streamId),
      );
      return const EngineResult(
        status: EngineStatus.scriptError,
        errorKind: EngineErrorKind.server,
        errorMessage: 'boom',
      );
    };
    final err = await r.runner.run(runRequest(installId: streamId));
    expect(err, isA<RunScriptError>());
    expect(err.contactedHosts, ['*.example.com']);
    expect(err.contactedHosts.join(','), isNot(contains(secret)));
  });

  test('a host the manifest does not declare is reported by name', () async {
    final engine = FakePluginEngine((_, fetch) async {
      await fetch(_fetchReq('https://Other.Example.org/a'));
      await fetch(_fetchReq('http://192.168.1.20:4533/rest'));
      return FakePluginEngine.okResult();
    });
    await start(engine: engine, fetchHandler: httpHandler());
    final outcome = await r.runner.run(runRequest());
    expect(outcome.contactedHosts, ['other.example.org', '192.168.1.20']);
  });

  test('contactedHosts uses its own distinct-host cap with hostsMore', () async {
    const cap = JobContext.maxContactedHosts;
    final hosts = [for (var i = 0; i < cap + 2; i++) 'h$i.example.com'];
    // Manifest allows at most 20 hosts; remaining distinct hosts come from a
    // user-saved URL list endpoint.
    final manifest = withMeta((m) => m['hosts'] = hosts.take(20).toList())
      ..['config'] = {
        'mirrors': {'title': 'Mirrors', 'mode': 'list', 'format': 'url'},
      };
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
    await start(
      engine: engine,
      fetchHandler: httpHandler(),
      manifest: manifest,
    );
    await h.config.setValue(demoPluginId, 'mirrors', [
      for (final host in hosts.skip(20)) 'https://$host',
    ]);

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
