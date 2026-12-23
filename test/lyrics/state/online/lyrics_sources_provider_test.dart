import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/playing_source_row.dart';
import 'package:hilody/src/lyrics/domain/online/source_prefs.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../../database/support/test_db.dart';
import '../../../plugins/data/store_test_support.dart';
import '../../../plugins/domain/plugin_test_support.dart';
import '../../../support/async_settle.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_app_paths.dart';

Map<String, Object?> _lyricsManifest(
  String name, {
  Map<String, Object?>? config,
}) {
  final json = validManifest();
  (json['metadata']! as Map<String, Object?>)['name'] = name;
  if (config != null) json['config'] = config;
  return json;
}

void main() {
  late AppDatabase db;
  late MemorySettingsStore settings;
  late ProviderContainer container;

  setUp(() {
    db = openTestDb();
    settings = MemorySettingsStore();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(
          TestAppPaths.single(Directory.systemTemp),
        ),
        settingsStoreProvider.overrideWithValue(settings),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> install(
    int n,
    Map<String, Object?> manifest, {
    PluginSource source = const PluginSource.file('demo.zip'),
    Map<String, Object> extra = const {},
  }) => container
      .read(pluginRowsProvider)
      .installOrRevive(
        testInstallId(n),
        draftOf(packageOf(manifest, extra)),
        source,
      );

  /// Listens so the stream providers stay alive, and waits for a value.
  List<LyricsSource> read() {
    container.listen(lyricsSourcesProvider, (_, _) {});
    return container.read(lyricsSourcesProvider);
  }

  Future<List<LyricsSource>> settled() async {
    container.listen(lyricsSourcesProvider, (_, _) {});
    await pumpEventQueue();
    return container.read(lyricsSourcesProvider);
  }

  test('empty and not loaded until the plugin list has a value', () async {
    container.listen(lyricsSourcesProvider, (_, _) {});
    expect(container.read(lyricsSourcesLoadedProvider), isFalse);
    expect(read(), isEmpty);
    await pumpEventQueue();
    expect(container.read(lyricsSourcesLoadedProvider), isTrue);
    expect(container.read(lyricsSourcesProvider), isEmpty);
  });

  test(
    'only lyrics plugins, in install order, with name and version',
    () async {
      await install(1, _lyricsManifest('One'));
      await install(
        2,
        translateManifest(),
        extra: {'src/translate.js': 'function execute() {}'},
      );
      await install(3, _lyricsManifest('Three'));
      final sources = await settled();
      expect([for (final s in sources) s.name], ['One', 'Three']);
      expect(sources.first.id, testInstallId(1));
      expect(sources.first.version, 3);
    },
  );

  test('a metadata plugin is no lyrics source and no music source', () async {
    await install(1, _lyricsManifest('One'));
    await install(
      2,
      metadataManifest(),
      extra: {'src/song.js': 'function execute() {}'},
    );
    expect([for (final s in await settled()) s.name], ['One']);
    // The online tab and the two free music sources are read from this.
    final rows = container.read(pluginRowsProvider);
    expect(await rows.watchStreaming().first, isEmpty);
  });

  test('repository installs start on, file and link installs off', () async {
    await install(
      1,
      _lyricsManifest('Repo'),
      source: const PluginSource.repo('https://r.example.com/p.json', 'repo'),
    );
    await install(2, _lyricsManifest('File'));
    await install(
      3,
      _lyricsManifest('Link'),
      source: const PluginSource.link('https://x.example.com/p.zip'),
    );
    final sources = await settled();
    expect(
      [for (final s in sources) (s.name, s.enabled, s.origin)],
      [
        ('Repo', true, LyricsSourceOrigin.repo),
        ('File', false, LyricsSourceOrigin.file),
        ('Link', false, LyricsSourceOrigin.link),
      ],
    );
  });

  test('saved order and switches apply, a removed plugin drops out', () async {
    await install(1, _lyricsManifest('One'));
    await install(2, _lyricsManifest('Two'));
    await install(3, _lyricsManifest('Three'));
    await container.read(lyricsOnlineSourcesProvider.notifier).set([
      SourcePref(testInstallId(3), on: true),
      SourcePref(testInstallId(9), on: true),
      SourcePref(testInstallId(1), on: true),
    ]);
    var sources = await settled();
    expect(
      [for (final s in sources) (s.name, s.enabled)],
      [('Three', true), ('One', true), ('Two', false)],
    );
    await container.read(pluginRowsProvider).remove(testInstallId(3));
    await pumpEventQueue();
    sources = container.read(lyricsSourcesProvider);
    expect([for (final s in sources) s.name], ['One', 'Two']);
  });

  test('a required field without a value is a needs-config problem', () async {
    await install(
      1,
      _lyricsManifest(
        'Keyed',
        config: {
          'token': {'title': 'Token', 'mode': 'input', 'required': true},
        },
      ),
    );
    var sources = await settled();
    expect(sources.single.problem, SourceProblem.needsConfig);
    expect(sources.single.askable, isFalse);
    await container
        .read(pluginConfigStoreProvider)
        .setValue(testInstallId(1), 'token', 'k');
    await pumpEventQueue();
    sources = container.read(lyricsSourcesProvider);
    expect(sources.single.problem, isNull);
    expect(sources.single.askable, isTrue);
  });

  test('a paused plugin carries the pause and clears when it ends', () async {
    await install(1, _lyricsManifest('One'));
    await settled();
    expect(container.read(lyricsSourcesProvider).single.problem, isNull);
    // A real timer ends the pause: long enough that a slow machine still
    // reads it paused, then polled until it ends.
    container
        .read(pluginPausesProvider)
        .pause(testInstallId(1), const Duration(milliseconds: 400));
    await pumpEventQueue();
    final paused = container.read(lyricsSourcesProvider).single;
    expect(paused.problem, SourceProblem.paused);
    expect(paused.pausedUntil, isNotNull);
    await until(
      () => container.read(lyricsSourcesProvider).single.problem == null,
      what: 'the pause to end',
    );
    await pumpEventQueue();
    final after = container.read(lyricsSourcesProvider).single;
    expect((after.problem, after.pausedUntil), (null, null));
  });

  test('a stored plugin.json that no longer parses is broken', () async {
    await install(1, _lyricsManifest('One'));
    await db.customStatement(
      "UPDATE plugins SET manifest_json = '{oops' WHERE install_id = ?",
      [testInstallId(1)],
    );
    final sources = await settled();
    expect(sources.single.problem, SourceProblem.broken);
  });

  test('the auto search setting defaults on and stores a bool', () async {
    expect(container.read(lyricsAutoSearchProvider), isTrue);
    await container.read(lyricsAutoSearchProvider.notifier).set(false);
    expect(settings.read('lyrics.auto_search'), false);
    expect(container.read(lyricsAutoSearchProvider), isFalse);
  });

  test(
    'the sources setting stores [{id, on}] and ignores a bad value',
    () async {
      await container.read(lyricsOnlineSourcesProvider.notifier).set([
        const SourcePref('a', on: false),
      ]);
      expect(settings.read('lyrics.online_sources'), [
        {'id': 'a', 'on': false},
      ]);
      final badStore = MemorySettingsStore();
      await badStore.write('lyrics.online_sources', 'nope');
      final bad = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(badStore)],
      );
      addTearDown(bad.dispose);
      expect(bad.read(lyricsOnlineSourcesProvider), isEmpty);
    },
  );

  group('source actions', () {
    List<String> names() => [
      for (final s in container.read(lyricsSourcesProvider)) s.name,
    ];

    test('switching writes the whole list and the lookup sees it', () async {
      await install(1, _lyricsManifest('One'));
      await install(2, _lyricsManifest('Two'));
      await settled();
      final actions = container.read(lyricsSourceActionsProvider);
      await actions.setEnabled(testInstallId(2), true);
      expect(settings.read('lyrics.online_sources'), [
        {'id': playingSourceId, 'on': true},
        {'id': testInstallId(1), 'on': false},
        {'id': testInstallId(2), 'on': true},
      ]);
      expect(
        [
          for (final s in container.read(lyricsSourcesProvider))
            if (s.enabled && s.askable) s.name,
        ],
        ['Two'],
      );
      await actions.setEnabled(testInstallId(2), false);
      expect(
        container.read(lyricsSourcesProvider).any((s) => s.enabled),
        isFalse,
      );
    });

    test('reordering applies the order of the given ids', () async {
      await install(1, _lyricsManifest('One'));
      await install(2, _lyricsManifest('Two'));
      await install(3, _lyricsManifest('Three'));
      await settled();
      final actions = container.read(lyricsSourceActionsProvider);
      await actions.reorder([
        testInstallId(2),
        testInstallId(3),
        testInstallId(1),
      ]);
      expect(names(), ['Two', 'Three', 'One']);
      await actions.reorder([
        testInstallId(1),
        testInstallId(2),
        testInstallId(3),
      ]);
      expect(names(), ['One', 'Two', 'Three']);
      expect(settings.read('lyrics.online_sources'), [
        {'id': playingSourceId, 'on': true},
        for (final n in [1, 2, 3]) {'id': testInstallId(n), 'on': false},
      ]);
    });

    test(
      'a plugin installed after the render stays put, a removed one drops',
      () async {
        await install(1, _lyricsManifest('One'));
        await install(2, _lyricsManifest('Two'));
        await settled();
        final shown = [testInstallId(2), testInstallId(1)];
        await install(3, _lyricsManifest('Three'));
        await pumpEventQueue();
        await container.read(lyricsSourceActionsProvider).reorder(shown);
        expect(names(), ['Two', 'One', 'Three']);
        await container.read(pluginRowsProvider).remove(testInstallId(2));
        await pumpEventQueue();
        await container.read(lyricsSourceActionsProvider).reorder([
          testInstallId(2),
          testInstallId(3),
          testInstallId(1),
        ]);
        expect(names(), ['Three', 'One']);
      },
    );

    test('an unknown id or the same value writes nothing', () async {
      await install(1, _lyricsManifest('One'));
      await settled();
      final actions = container.read(lyricsSourceActionsProvider);
      expect(await actions.setEnabled('nope', true), isFalse);
      expect(await actions.setEnabled(testInstallId(1), false), isFalse);
      await actions.reorder([testInstallId(1)]);
      await actions.reorder(['gone']);
      expect(settings.read('lyrics.online_sources'), isNull);
    });
  });

  group('the whole list', () {
    List<String> ids() => [
      for (final s in container.read(lyricsSourceListProvider)) s.id,
    ];

    List<Object?> stored() =>
        settings.read('lyrics.online_sources')! as List<Object?>;

    Future<void> listed() async {
      container.listen(lyricsSourceListProvider, (_, _) {});
      await pumpEventQueue();
    }

    test('nothing saved: the row is first and on', () async {
      await install(1, _lyricsManifest('One'));
      await install(2, _lyricsManifest('Two'));
      await listed();
      expect(ids(), [playingSourceId, testInstallId(1), testInstallId(2)]);
      expect(container.read(lyricsSourceListProvider).first.enabled, isTrue);
      // Reading writes nothing.
      expect(settings.read('lyrics.online_sources'), isNull);
    });

    test('lyricsSourcesProvider stays plugins only', () async {
      await install(1, _lyricsManifest('One'));
      await settled();
      expect(
        [for (final s in container.read(lyricsSourcesProvider)) s.id],
        [testInstallId(1)],
      );
    });

    test('a toggle keeps the row where it is', () async {
      await install(1, _lyricsManifest('One'));
      await install(2, _lyricsManifest('Two'));
      await container.read(lyricsOnlineSourcesProvider.notifier).set([
        SourcePref(testInstallId(2), on: true),
        const SourcePref(playingSourceId, on: false),
        SourcePref(testInstallId(1), on: true),
      ]);
      await listed();
      await container
          .read(lyricsSourceActionsProvider)
          .setEnabled(testInstallId(1), false);
      expect(stored(), [
        {'id': testInstallId(2), 'on': true},
        {'id': playingSourceId, 'on': false},
        {'id': testInstallId(1), 'on': false},
      ]);
    });

    test('the row can be switched like a plugin', () async {
      await install(1, _lyricsManifest('One'));
      await listed();
      final actions = container.read(lyricsSourceActionsProvider);
      expect(await actions.setEnabled(playingSourceId, false), isTrue);
      expect(container.read(lyricsSourceListProvider).first.enabled, isFalse);
      expect(await actions.setEnabled(playingSourceId, false), isFalse);
    });

    test('a drag of plugin ids keeps the row at its index', () async {
      await install(1, _lyricsManifest('One'));
      await install(2, _lyricsManifest('Two'));
      await install(3, _lyricsManifest('Three'));
      await container.read(lyricsOnlineSourcesProvider.notifier).set([
        SourcePref(testInstallId(1), on: true),
        const SourcePref(playingSourceId, on: true),
        SourcePref(testInstallId(2), on: true),
        SourcePref(testInstallId(3), on: true),
      ]);
      await listed();
      await container.read(lyricsSourceActionsProvider).reorder([
        testInstallId(3),
        testInstallId(2),
        testInstallId(1),
      ]);
      expect(ids(), [
        testInstallId(3),
        playingSourceId,
        testInstallId(2),
        testInstallId(1),
      ]);
    });

    test('a drag that includes the row moves it', () async {
      await install(1, _lyricsManifest('One'));
      await listed();
      await container.read(lyricsSourceActionsProvider).reorder([
        testInstallId(1),
        playingSourceId,
      ]);
      expect(ids(), [testInstallId(1), playingSourceId]);
    });

    test(
      'an install and an uninstall write nothing and keep the row',
      () async {
        await install(1, _lyricsManifest('One'));
        await container.read(lyricsOnlineSourcesProvider.notifier).set([
          SourcePref(testInstallId(1), on: true),
          const SourcePref(playingSourceId, on: false),
        ]);
        await listed();
        await install(2, _lyricsManifest('Two'));
        await pumpEventQueue();
        await container.read(pluginRowsProvider).remove(testInstallId(1));
        await pumpEventQueue();
        expect(ids(), [playingSourceId, testInstallId(2)]);
        expect(container.read(lyricsSourceListProvider).first.enabled, isFalse);
        expect(stored(), [
          {'id': testInstallId(1), 'on': true},
          {'id': playingSourceId, 'on': false},
        ]);
      },
    );

    test('nothing is written before the plugin list is loaded', () async {
      await container.read(lyricsOnlineSourcesProvider.notifier).set([
        SourcePref(testInstallId(1), on: true),
        const SourcePref(playingSourceId, on: true),
      ]);
      final before = stored();
      expect(container.read(lyricsSourcesLoadedProvider), isFalse);
      final actions = container.read(lyricsSourceActionsProvider);
      expect(await actions.setEnabled(playingSourceId, false), isFalse);
      await actions.reorder([playingSourceId, testInstallId(1)]);
      expect(stored(), before);
    });
  });
}
