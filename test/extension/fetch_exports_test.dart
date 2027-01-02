import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';

import '../database/support/test_db.dart';
import '../online/tracks/tracks_test_support.dart';
import '../plugins/data/store_test_support.dart';

/// Answers one address itself and hands every other request on.
class _Wrapper implements PluginFetchHandler {
  _Wrapper(this.inner);

  final PluginFetchHandler inner;

  @override
  Future<EngineFetchResponse> handle(
    EngineFetchRequest request,
    JobContext context,
  ) async => request.url.startsWith('app-own:')
      ? EngineFetchResponse(
          outcome: EngineFetchOutcome.ok,
          status: 200,
          url: request.url,
          body: Uint8List(0),
        )
      : inner.handle(request, context);
}

void main() {
  test('the fetch and loopback export group is complete', () {
    final lines = File('lib/hilody.dart').readAsLinesSync();
    final group = lines
        .skipWhile(
          (l) => !l.startsWith('// What an extension wraps the plugin `fetch`'),
        )
        .takeWhile((l) => l.isNotEmpty)
        .join(' ');
    final exports = [
      for (final m in RegExp(r'export\s[^;]*;').allMatches(group))
        m[0]!.replaceAll(RegExp(r'\s+'), ' '),
    ];
    expect(exports, [
      "export 'src/plugins/data/run/fetch_handler.dart' show JobContext, PluginFetchHandler;",
      "export 'src/plugins/data/run/run_cancel.dart' show RunCancel;",
      "export 'src/plugins/domain/run/plugin_engine.dart' show EngineFetchOutcome, EngineFetchRequest, EngineFetchResponse;",
      "export 'src/plugins/domain/package/plugin_kind.dart' show PluginKind;",
      "export 'src/plugins/domain/package/plugin_manifest.dart' show PluginManifest;",
      "export 'src/plugins/state/installed_manifest_provider.dart';",
      "export 'src/plugins/state/plugin_run_provider.dart' show baseFetchHandlerProvider, pluginFetchHandlerProvider;",
      "export 'src/plugins/state/source_problems_provider.dart';",
      "export 'src/playback/data/stream_proxy/loopback_listener.dart' show BindServer, LoopbackListener;",
      "export 'src/playback/data/stream_proxy/proxy_limits.dart' show ProxyLimits;",
      "export 'src/playback/data/stream_proxy/proxy_routes.dart' show RouteHandler;",
      "export 'src/playback/data/stream_proxy/proxy_token.dart' show ProxyToken;",
      "export 'src/online/state/source/source_group_provider.dart';",
      "export 'src/screens/plugins/plugin_slots.dart' hide readSlot;",
    ]);
  });

  test('a wrapper reads the app handler and answers in its place', () async {
    final container = ProviderContainer(
      overrides: [
        pluginFetchHandlerProvider.overrideWith(
          (ref) => _Wrapper(ref.watch(baseFetchHandlerProvider)),
        ),
      ],
    );
    addTearDown(container.dispose);
    final handler = container.read(pluginFetchHandlerProvider);
    EngineFetchRequest request(String url) => EngineFetchRequest(
      installId: 'a',
      method: 'GET',
      url: url,
      headers: const [],
      body: Uint8List(0),
      deadlineMs: 1000,
      maxSends: 1,
    );
    final context = JobContext(installId: 'a', job: 1, cancel: RunCancel());

    final own = await handler.handle(request('app-own:x'), context);
    expect(own.outcome, EngineFetchOutcome.ok);
    // The app's handler still judges the rest: this scheme is refused.
    final other = await handler.handle(request('other:x'), context);
    expect(other.outcome, isNot(EngineFetchOutcome.ok));
    expect(
      (handler as _Wrapper).inner,
      same(container.read(baseFetchHandlerProvider)),
    );
  });

  test('without an override the runner reads the app handler', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      container.read(pluginFetchHandlerProvider),
      same(container.read(baseFetchHandlerProvider)),
    );
  });

  test('the manifest of an install keeps its own text and settings', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final rows = PluginRows(db);
    final id = testInstallId(1);
    await installStreaming(
      rows,
      installId: id,
      source: const PluginSource.repo('https://repo.example/a.json', 'a'),
      manifest: streamingWith(name: 'A', script: {'music.search': 's.js'}),
    );
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    final read = container.read(installedManifestProvider);

    final held = await read(id);
    expect(held!.manifest.name, 'A');
    expect(held.json, (await rows.liveById(id))!.manifestJson);
    expect(held.config, isEmpty);
    await rows.remove(id);
    expect(await read(id), isNull);
  });
}
