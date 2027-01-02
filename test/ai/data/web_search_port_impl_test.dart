import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/web_search_port_impl.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/parts_codec.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/web_search_port.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/domain/run/plugin_engine.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../plugins/data/install_test_support.dart';
import '../../plugins/run/support/fake_plugin_engine.dart';
import '../../plugins/run/support/runner_support.dart';

const _key = 'tvly-secret-12345';

Map<String, Object?> _manifest(String name) => {
  'metadata': {'apiVersion': 1, 'name': name, 'version': 1, 'author': 'hilody'},
  'script': {'web.search': 'search.js'},
  'config': {
    'apiKey': {
      'title': 'API key',
      'mode': 'input',
      'format': 'text',
      'required': true,
    },
  },
};

final _tavily = fileInstallId('Tavily', 'hilody');
final _other = fileInstallId('Other', 'hilody');

String _answer([int count = 1]) => jsonEncode({
  'results': [
    for (var i = 0; i < count; i++)
      {'title': 'T$i', 'url': 'https://example.com/$i', 'snippet': 's'},
  ],
});

void main() {
  late InstallHarness h;
  late RunnerHarness r;
  late String? stored;
  final sent = <ToolSent>[];

  setUp(() {
    h = InstallHarness();
    r = RunnerHarness(h);
    stored = null;
    sent.clear();
  });
  tearDown(() async {
    r.dispose();
    await h.dispose();
  });

  Future<void> install(String name, {bool withKey = true}) async {
    await r.install(manifest: _manifest(name));
    if (withKey) {
      await h.actions.configWrites.setValue(
        fileInstallId(name, 'hilody'),
        'apiKey',
        _key,
      );
    }
  }

  WebSearchPortImpl port() => WebSearchPortImpl(
    readPlugins: () async => (
      installed: [
        for (final row in await h.rows.live())
          if (row.kind == PluginKind.web.wire) row,
      ],
      stored: stored,
    ),
    readPluginRows: () => h.rows,
    readConfigStore: () => h.config,
    readPauses: () => r.pauses,
    readRunner: () => r.runner,
    cancelPollInterval: const Duration(milliseconds: 5),
  );

  Future<WebSearchAnswer> search({
    bool accept = true,
    bool Function()? cancelled,
  }) => port().search(
    '  flutter  ',
    WebSearchCtx(
      cancelled: cancelled ?? () => false,
      recordSent: (record) async {
        sent.add(record);
        return accept;
      },
      deadlineAt: DateTime.now().add(const Duration(seconds: 25)),
    ),
  );

  test('records the query, runs the plugin and reads the results', () async {
    await install('Tavily');
    r.engine.script = (_, _) async => FakePluginEngine.okResult(_answer(7));

    final answer = await search() as WebSearchFound;

    expect(answer.results, hasLength(webSearchLimit));
    expect(jsonDecode(r.engine.requests.single.inputJson), {
      'query': 'flutter',
      'limit': 5,
    });
    expect(sent.single.state, SentState.started);
    expect(sent.single.runs.single.fields.single.value, 'flutter');
    expect(answer.sent.state, SentState.finished);
    expect(answer.sent.source, 'Tavily');
  });

  test('a refused record runs nothing', () async {
    await install('Tavily');

    final answer = await search(accept: false) as WebSearchFailed;

    expect(answer.kind, WebSearchFailure.notRecorded);
    expect(r.engine.requests, isEmpty);
  });

  test('no plugin, no key and an unpicked choice send nothing', () async {
    expect((await search() as WebSearchFailed).kind, WebSearchFailure.noPlugin);

    await install('Tavily', withKey: false);
    expect(
      (await search() as WebSearchFailed).kind,
      WebSearchFailure.needsSetup,
    );

    await install('Other');
    // The picked plugin is gone and two are left.
    stored = 'removed';
    expect(
      (await search() as WebSearchFailed).kind,
      WebSearchFailure.needsChoice,
    );
    expect(sent, isEmpty);
    expect(r.engine.requests, isEmpty);
  });

  test('the picked plugin is the one that runs', () async {
    await install('Tavily');
    await install('Other');
    stored = _other;
    r.engine.script = (_, _) async => FakePluginEngine.okResult(_answer());

    await search();

    expect(r.engine.requests.single.installId, _other);
  });

  test('results win over a 429; none after a 429 is rate limited', () async {
    await install('Tavily');
    var output = _answer();
    r.engine.script = (_, _) async => EngineResult(
      status: EngineStatus.ok,
      outputJson: output,
      fetchFailure: const FetchFailureInfo(kind: FetchFailureKind.rateLimited),
    );

    expect(await search(), isA<WebSearchFound>());

    output = jsonEncode({'results': <Object?>[]});
    expect(
      (await search() as WebSearchFailed).kind,
      WebSearchFailure.rateLimited,
    );
    // Both ran: the second answer is not just a pause.
    expect(r.engine.requests, hasLength(2));
  });

  test('the plugin message reaches neither the answer nor the log', () async {
    await install('Tavily');
    r.engine.script = (_, _) async => const EngineResult(
      status: EngineStatus.scriptError,
      errorKind: EngineErrorKind.auth,
      errorMessage: 'bad key $_key for flutter',
    );

    final answer = await search() as WebSearchFailed;
    await h.logs.whenIdle();

    expect(answer.kind, WebSearchFailure.auth);
    expect(encodeParts([answer.sent.toPart('c')]), isNot(contains(_key)));
    final log = await h.logs.fileOf(_tavily)!.readAsString();
    expect(log, isNot(contains(_key)));
    // The stored key is masked anyway; the words of the plugin and the query
    // are only kept out by the run's own settings.
    expect(log, isNot(contains('bad key')));
    expect(log, isNot(contains('flutter')));
  });

  test('a stop cancels the run in flight', () async {
    await install('Tavily');
    var stopped = false;
    r.engine.script = (request, _) {
      stopped = true;
      return r.engine.untilCancelled(request.job);
    };

    final answer = await search(cancelled: () => stopped) as WebSearchFailed;

    expect(answer.kind, WebSearchFailure.cancelled);
    expect(r.engine.cancelled, isNotEmpty);
    expect(answer.sent.state, SentState.finished);
  });
}
