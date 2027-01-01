import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/platform/domain/web_cookies.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/domain/net/plugin_fetch_rules.dart';
import 'package:hilody/src/plugins/data/logs/plugin_log_reader.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:hilody/src/plugins/data/net/plugin_http_stream.dart';
import 'package:hilody/src/plugins/data/run/fetch_handler.dart';
import 'package:hilody/src/plugins/data/run/plugin_limiter.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/data/run/stream_fetch_handler.dart';
import 'package:hilody/src/plugins/data/run/stream_table.dart';
import 'package:hilody/src/plugins/domain/run/plugin_engine.dart';
import 'package:hilody/src/plugins/domain/run/run_request.dart';
import 'package:hilody/src/platform/state/web_view_provider.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/web_session_provider.dart';

import '../../support/async_settle.dart';
import '../../support/fake_web_cookie_store.dart';
import '../../support/memory_settings_store.dart';
import '../data/install_test_support.dart';
import '../domain/chat_test_support.dart' show chatManifest;
import '../fixtures/zip_builders.dart';
import '../domain/plugin_test_support.dart';
import '../net/net_test_support.dart';
import '../state/state_test_support.dart';
import 'support/fake_plugin_engine.dart';
import 'support/runner_support.dart';

const _id = 'plug-1';
const _host = 'repo.example.test';
const _secret = 'sessionvalue0123456789';
const _ask = ('X-Hilody-Session', '1');

class _FlushCountingStore extends MemorySettingsStore {
  int flushes = 0;

  @override
  Future<void> flush() async => flushes++;
}

/// Records what would have gone out and answers 200.
class _RecordingHttp extends PluginHttpClient {
  final sent = <PluginHttpRequest>[];

  @override
  Future<Result<PluginHttpResponse, PluginHttpFailure>> send(
    PluginHttpRequest request, {
    required Duration deadline,
    CancelToken? cancel,
    void Function()? onSending,
  }) async {
    sent.add(request);
    return Ok(
      PluginHttpResponse(status: 200, headers: const [], body: Uint8List(0)),
    );
  }
}

void main() {
  late TestServer server;
  late RecordingDialer dialer;
  late FakeResolver resolver;
  late FakeWebCookieStore cookies;

  setUp(() async {
    server = await TestServer.start(secure: true);
    server.handler = (r) async {
      r.response.headers.add('set-cookie', 'fresh=abcdefghij123; Path=/');
      r.response.headers.add('x-kept', 'yes');
      await r.response.close();
    };
    dialer = RecordingDialer((_, _) => server.port);
    resolver = FakeResolver({
      for (final h in [_host, 'sub.$_host', 'other.example.test'])
        h: [fakePublicIp],
    });
    cookies = FakeWebCookieStore([
      WebCookie('SID', _secret, domain: _host, path: '/'),
      // Another site: the system may hand it over, the app must not.
      WebCookie('evil', 'notforthishost', domain: 'ample.test', path: '/'),
    ]);
  });

  tearDown(() => server.close());

  PluginHttpClient http() => PluginHttpClient(
    resolver: resolver.call,
    dialer: dialer.call,
    context: trustingTestCert(),
  );

  HttpPluginFetchHandler handler() => HttpPluginFetchHandler(
    http: http(),
    limiter: PluginLimiter(spacing: Duration.zero),
    cookies: cookies,
  );

  JobContext job({
    String? sessionHost = _host,
    bool Function()? sessionAllowed,
  }) => JobContext(
    installId: _id,
    job: 1,
    cancel: RunCancel(),
    sessionHost: sessionHost,
    sessionAllowed: sessionAllowed ?? () => true,
  );

  EngineFetchRequest req(
    String url, {
    String installId = _id,
    String method = 'GET',
    List<(String, String)> headers = const [_ask],
  }) => EngineFetchRequest(
    installId: installId,
    method: method,
    url: url,
    headers: headers,
    body: Uint8List(0),
    deadlineMs: 5000,
    maxSends: 1,
  );

  String? sent(String name) => server.requests.single.headers.value(name);

  test('a request that asks gets the cookies of its own url', () async {
    final r = await handler().handle(req('https://$_host/a'), job());
    expect(r.outcome, EngineFetchOutcome.ok);
    expect(sent('cookie'), 'SID=$_secret');
    expect(sent('x-hilody-session'), isNull);
  });

  test('a cookie no header can carry is left out, the others go', () async {
    cookies.cookies.addAll([
      WebCookie('ten', 'Nguyễn', domain: _host, path: '/'),
      WebCookie('tên', 'a', domain: _host, path: '/'),
    ]);
    final r = await handler().handle(req('https://$_host/a'), job());
    expect(r.outcome, EngineFetchOutcome.ok);
    expect(sent('cookie'), 'SID=$_secret');
  });

  test('the asking header is never a header to send', () {
    expect(pluginRequestHeaders([_ask])!.headers, isEmpty);
  });

  test('a request that does not ask never has a cookie', () async {
    await handler().handle(req('https://$_host/a', headers: []), job());
    expect(sent('cookie'), isNull);
  });

  test('not allowed: refused, nothing sent, nothing read', () async {
    final r = await handler().handle(
      req('https://$_host/a'),
      job(sessionHost: null),
    );
    expect(r.outcome, EngineFetchOutcome.notConsented);
    expect(server.requests, isEmpty);
    expect(dialer.dialed, isEmpty);
  });

  test('only a GET over https to exactly that host', () async {
    final bad = [
      req('https://$_host/', method: 'POST'),
      req('http://$_host/'),
      req('http://$_host:443/'),
      req('https://sub.$_host/'),
      req('https://other.example.test/'),
      req('https://$_host./'),
      req('https://$_host:8443/'),
    ];
    for (final c in bad) {
      final r = await handler().handle(c, job());
      expect(
        r.outcome,
        EngineFetchOutcome.invalidRequest,
        reason: '${c.method} ${c.url}',
      );
    }
    expect(server.requests, isEmpty);
    expect(dialer.dialed, isEmpty);
    expect(cookies.reads, 0);
  });

  test(
    'only the harmless script headers go, set-cookie never comes back',
    () async {
      final r = await handler().handle(
        req(
          'https://$_host/a',
          headers: [
            _ask,
            ('Cookie', 'SID=forged'),
            ('Origin', 'https://evil.example.test'),
            ('Authorization', 'Bearer abc'),
            ('X-HTTP-Method-Override', 'DELETE'),
            ('User-Agent', 'mine'),
            ('Accept', 'application/json'),
            ('Accept-Language', 'vi'),
          ],
        ),
        job(),
      );
      expect(sent('cookie'), 'SID=$_secret');
      expect(sent('origin'), isNull);
      expect(sent('authorization'), isNull);
      expect(sent('x-http-method-override'), isNull);
      expect(sent('user-agent'), 'mine');
      expect(sent('accept'), 'application/json');
      expect(sent('accept-language'), 'vi');
      final names = r.headers.map((h) => h.$1);
      expect(names, contains('x-kept'));
      expect(names, isNot(contains('set-cookie')));
    },
  );

  test('a redirect is the answer: the cookies go nowhere else', () async {
    server.handler = (r) async {
      r.response.statusCode = 302;
      r.response.headers.add('location', 'https://other.example.test/');
      await r.response.close();
    };
    final r = await handler().handle(req('https://$_host/a'), job());
    expect(r.status, 302);
    expect(server.requests, hasLength(1));
  });

  test('cookies that cannot be read: the request goes without', () async {
    cookies.hold = Future.error(StateError('no jar'))..ignore();
    final r = await handler().handle(req('https://$_host/a'), job());
    expect(r.outcome, EngineFetchOutcome.ok);
    expect(sent('cookie'), isNull);
  });

  test('allowed no more before the read: no cookie is read', () async {
    final r = await handler().handle(
      req('https://$_host/a'),
      job(sessionAllowed: () => false),
    );
    expect(r.outcome, EngineFetchOutcome.notConsented);
    expect(cookies.reads, 0);
    expect(server.requests, isEmpty);
  });

  test('taken back while the cookies are read: nothing is sent', () async {
    final read = Completer<void>();
    cookies.hold = read.future;
    var allowed = true;
    final answer = handler().handle(
      req('https://$_host/a'),
      job(sessionAllowed: () => allowed),
    );
    await until(() => cookies.reads == 1);
    allowed = false;
    read.complete();
    expect((await answer).outcome, EngineFetchOutcome.notConsented);
    expect(server.requests, isEmpty);
    expect(dialer.dialed, isEmpty);
  });

  test('a streamed request cannot ask', () async {
    final streams = StreamFetchHandler(
      http: PluginHttpStreamClient(http()),
      limiter: PluginLimiter(spacing: Duration.zero),
    );
    final table = StreamTable(RunCancel());
    final r = await streams.handle(
      EngineStreamCall(
        installId: _id,
        op: EngineStreamOp.open,
        stream: 1,
        request: req('https://$_host/a'),
      ),
      job(),
      table,
    );
    expect(r.outcome, EngineFetchOutcome.invalidRequest);
    expect(server.requests, isEmpty);
  });

  test('a run request has no session unless it says so', () {
    final request = PluginRunRequest(
      installId: _id,
      script: 'music.home',
      timeout: Duration.zero,
    );
    expect(request.webSession, isFalse);
  });

  test('a permission taken back is flushed to disk at once', () async {
    final store = _FlushCountingStore();
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(store),
        deviceIdProvider.overrideWithValue('test-device'),
      ],
    );
    addTearDown(container.dispose);
    final grants = container.read(webSessionProvider.notifier);
    await grants.allow(_id, (installedAt: 1, host: _host));
    expect(store.flushes, 0);
    await grants.revoke(_id);
    expect(store.flushes, 1);
  });

  group('through the runner', () {
    late InstallHarness h;
    late RunnerHarness r;
    final outcomes = <EngineFetchOutcome>[];
    final configs = <List<(String, String)>>[];

    Future<void> start(String? allowedHost) async {
      outcomes.clear();
      configs.clear();
      h = InstallHarness();
      final engine = FakePluginEngine((request, fetch) async {
        configs.add(request.config);
        // A package with role names gets `cacheStorage`.
        expect(request.cacheKey, isNotNull);
        final answer = await fetch(
          req('https://$_host/a', installId: request.installId),
        );
        outcomes.add(answer.outcome);
        // A page that prints the cookie back: the log still hides it.
        return EngineResult(
          status: EngineStatus.ok,
          outputJson: '[]',
          logs: ['page says $_secret'],
        );
      });
      r = RunnerHarness(
        h,
        engine: engine,
        fetchHandler: handler(),
        sessionHostOf: (_, _) =>
            allowedHost == null ? null : (host: allowedHost, revocations: 0),
      );
      await r.install(
        manifest: withConfig({
          // A setting under the app's key never reaches the script.
          'webSession': {
            'title': 'Mine',
            'mode': 'input',
            'format': 'text',
            'default': 'yes',
          },
        }),
      );
    }

    tearDown(() async {
      r.dispose();
      await h.dispose();
    });

    Future<void> run({required bool webSession}) => r.runner.run(
      PluginRunRequest(
        installId: demoPluginId,
        script: 'lyrics.search',
        timeout: const Duration(seconds: 30),
        webSession: webSession,
      ),
    );

    Iterable<(String, String)> flag() =>
        configs.single.where((e) => e.$1 == 'webSession');

    test('allowed and asked for: localConfig says true, cookies go', () async {
      await start(_host);
      await run(webSession: true);
      expect(flag(), [('webSession', 'true')]);
      expect(outcomes, [EngineFetchOutcome.ok]);
      expect(sent('cookie'), 'SID=$_secret');
      await h.logs.whenIdle();
      final events = await PluginLogReader(h.logs).readLog(demoPluginId);
      final written = jsonEncode([for (final e in events) e.toJson()]);
      expect(written, contains('page says'));
      expect(written, isNot(contains(_secret)));
    });

    test('a run that did not ask for it gets nothing', () async {
      await start(_host);
      await run(webSession: false);
      expect(flag(), isEmpty);
      expect(outcomes, [EngineFetchOutcome.notConsented]);
      expect(server.requests, isEmpty);
    });

    test('a plugin the user did not allow gets nothing', () async {
      await start(null);
      await run(webSession: true);
      expect(flag(), isEmpty);
      expect(outcomes, [EngineFetchOutcome.notConsented]);
    });
  });

  test('an AI plugin gets no session, whatever the caller asks', () async {
    for (final (manifest, script) in [
      (aiManifest(), 'translate.lines'),
      (chatManifest(), 'chat.reply'),
    ]) {
      final h = InstallHarness();
      addTearDown(h.dispose);
      final asked = <List<String>>[];
      final r = RunnerHarness(
        h,
        engine: FakePluginEngine((request, fetch) async {
          asked.add([for (final e in request.config) e.$1]);
          return const EngineResult(status: EngineStatus.ok, outputJson: '[]');
        }),
        sessionHostOf: (_, _) => (host: _host, revocations: 0),
      );
      addTearDown(r.dispose);
      final held = await h.prepareFile(
        validZip(
          manifest: manifest,
          extra: {'src/${script.split('.').first}.js': 'x'},
        ),
      );
      final installed = await h.actions.installer.install(held.token);
      final id = (installed as Installed).installId;
      if (script == 'chat.reply') await h.config.setValue(id, 'apiKeys', 'k');

      await r.runner.run(
        PluginRunRequest(
          installId: id,
          script: script,
          timeout: const Duration(seconds: 30),
          webSession: true,
        ),
      );
      expect(asked.single, isNot(contains('webSession')), reason: script);
    }
  });

  test('pluginRunnerProvider joins the jar, the grant and the run', () async {
    // A manifest's site must be a public name, which the test server's
    // certificate is not: here the HTTP client is the edge that is faked.
    const site = 'music.example.com';
    cookies.cookies.add(
      const WebCookie('SID', _secret, domain: site, path: '/'),
    );
    final wire = _RecordingHttp();
    final h = InstallHarness();
    addTearDown(h.dispose);
    final installer = RunnerHarness(h);
    addTearDown(installer.dispose);
    await installer.install(
      manifest: withMeta((m) => m['webPage'] = 'https://$site/'),
    );
    final row = (await h.rows.byId(demoPluginId))!;

    StateHarness app({bool webView = true}) {
      final state = StateHarness(
        more: [
          pluginEngineProvider.overrideWithValue(
            FakePluginEngine((request, fetch) async {
              final answer = await fetch(
                req('https://$site/a', installId: request.installId),
              );
              return EngineResult(
                status: EngineStatus.ok,
                outputJson: jsonEncode(answer.outcome.name),
              );
            }),
          ),
          webViewSupportedProvider.overrideWithValue(webView),
          webCookieStoreProvider.overrideWithValue(cookies),
          pluginHttpClientProvider.overrideWithValue(wire),
          pluginRowsProvider.overrideWithValue(h.rows),
          pluginFilesProvider.overrideWithValue(h.files),
          pluginConfigStoreProvider.overrideWithValue(h.config),
          pluginStorageStoreProvider.overrideWithValue(h.storage),
        ],
      );
      addTearDown(state.dispose);
      return state;
    }

    Future<Object?> run(StateHarness state) async {
      final outcome = await state.container
          .read(pluginRunnerProvider)
          .run(
            PluginRunRequest(
              installId: demoPluginId,
              script: 'lyrics.search',
              timeout: const Duration(seconds: 30),
              webSession: true,
            ),
          );
      return jsonDecode((outcome as RunOk).outputJson);
    }

    final state = app();
    final grants = state.container.read(webSessionProvider.notifier);
    Future<void> allow({int? installedAt, String host = site}) => grants.allow(
      demoPluginId,
      (installedAt: installedAt ?? row.installedAt, host: host),
    );

    expect(await run(state), 'notConsented', reason: 'not switched on');
    await allow(installedAt: row.installedAt + 1);
    expect(await run(state), 'notConsented', reason: 'another install');
    await allow(host: 'other.example.test');
    expect(await run(state), 'notConsented', reason: 'another site');
    expect(wire.sent, isEmpty);

    await allow();
    expect(await run(state), 'ok');
    expect(wire.sent.single.headers['cookie'], 'SID=$_secret');

    // Taken back while the run reads the jar.
    final read = Completer<void>();
    cookies.hold = read.future;
    final reads = cookies.reads;
    final running = run(state);
    await until(() => cookies.reads > reads);
    await grants.revoke(demoPluginId);
    read.complete();
    expect(await running, 'notConsented');
    expect(wire.sent, hasLength(1));

    final bare = app(webView: false);
    await bare.container.read(webSessionProvider.notifier).allow(demoPluginId, (
      installedAt: row.installedAt,
      host: site,
    ));
    expect(await run(bare), 'notConsented', reason: 'no WebView here');
    expect(wire.sent, hasLength(1));
  });
}
