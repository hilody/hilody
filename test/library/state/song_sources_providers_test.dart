import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/state/song_lookup/song_sources_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/package/manifest_parser.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../support/memory_settings_store.dart';

class _Rows implements PluginRows {
  @override
  PluginManifest? manifestOf(PluginRow row) =>
      parseManifest(row.manifestJson).fold((manifest) => manifest, (_) => null);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PluginRow _plugin(String id, {String origin = 'repo', bool song = true}) =>
    PluginRow(
      installId: id,
      kind: PluginKind.metadata.wire,
      name: id.toUpperCase(),
      version: 1,
      apiVersion: 1,
      manifestJson: jsonEncode({
        'metadata': {
          'apiVersion': 1,
          'type': 'metadata',
          'name': id,
          'version': 1,
          'hosts': ['musicbrainz.org'],
        },
        'script': {if (song) 'song': 'song.js'},
      }),
      packageSha256: 'x',
      origin: origin,
      consentedHostsJson: '[]',
      installedAt: 1,
      updatedAt: 1,
    );

void main() {
  late MemorySettingsStore store;
  late StreamController<List<PluginRow>> rows;
  late ProviderContainer container;

  setUp(() {
    store = MemorySettingsStore();
    rows = StreamController();
    container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(store),
        pluginRowsProvider.overrideWithValue(_Rows()),
        installedPluginsProvider.overrideWith((ref) => rows.stream),
      ],
    );
    addTearDown(container.dispose);
    container.listen(songSourcesProvider, (_, _) {});
  });

  SongSourceActions actions() => container.read(songSourceActionsProvider);

  List<String>? shown() => container
      .read(songSourcesProvider)
      ?.map((s) => '${s.id}${s.enabled ? '' : '-'}')
      .toList();

  Future<void> install(List<PluginRow> list) async {
    rows.add(list);
    await pumpEventQueue();
  }

  test(
    'all on in install order, from a file too; no song script, no row',
    () async {
      await install([
        _plugin('a'),
        _plugin('b', origin: 'file'),
        _plugin('c', song: false),
      ]);
      expect(shown(), ['a', 'b']);
      expect(container.read(songSourcesProvider)!.first.name, 'A');
    },
  );

  test('the order and switches are saved', () async {
    await install([_plugin('a'), _plugin('b'), _plugin('c')]);
    await actions().setEnabled('b', false);
    await actions().reorder(['c', 'b', 'a']);
    expect(shown(), ['c', 'b-', 'a']);
    expect(store.read('library.song_sources'), [
      {'id': 'c', 'on': true},
      {'id': 'b', 'on': false},
      {'id': 'a', 'on': true},
    ]);
    // Seen before one was removed and one installed.
    await install([_plugin('a'), _plugin('b'), _plugin('d')]);
    await actions().reorder(['a', 'c', 'b']);
    expect(shown(), ['a', 'b-', 'd']);
  });

  test('a reorder keeps a source the screen did not list', () async {
    await install([_plugin('a'), _plugin('b'), _plugin('c')]);
    await actions().setEnabled('c', false);
    await actions().reorder(['b', 'a']);
    expect(shown(), ['b', 'a', 'c-']);
  });

  test('a switch that does not change writes nothing', () async {
    await install([_plugin('a')]);
    await actions().setEnabled('a', true);
    expect(store.read('library.song_sources'), isNull);
  });

  test('a repeated id is saved once', () async {
    await install([_plugin('a'), _plugin('b')]);
    await actions().reorder(['b', 'b', 'a']);
    expect(store.read('library.song_sources'), [
      {'id': 'b', 'on': true},
      {'id': 'a', 'on': true},
    ]);
  });

  test('a removed plugin drops out and comes back at the end, on', () async {
    await install([_plugin('a'), _plugin('b')]);
    await actions().setEnabled('a', false);
    await install([_plugin('b')]);
    expect(shown(), ['b']);
    await actions().setEnabled('b', false);
    await install([_plugin('b'), _plugin('a')]);
    expect(shown(), ['b-', 'a']);
  });

  test('nothing is written before the plugins are known', () async {
    await store.write('library.song_sources', [
      {'id': 'a', 'on': false},
    ]);
    expect(shown(), isNull);
    await actions().setEnabled('a', true);
    await actions().reorder(['b']);
    expect(store.read('library.song_sources'), [
      {'id': 'a', 'on': false},
    ]);
  });
}
