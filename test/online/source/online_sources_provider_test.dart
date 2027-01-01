import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/online/domain/source/source_list.dart';
import 'package:hilody/src/online/state/source/online_source_prefs_provider.dart';
import 'package:hilody/src/online/state/source/online_sources_provider.dart';
import 'package:hilody/src/platform/domain/settings_store.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/data/install/sweep_and_restore.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/free_rule.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/streaming_slot_preference.dart';

import '../../database/support/test_db.dart';
import '../../plugins/data/services_test_support.dart' show tempDir;
import '../../plugins/data/store_test_support.dart';
import '../../plugins/domain/plugin_test_support.dart';
import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';

const _url = 'https://repo.example.com/plugins.json';

class _License implements LicenseService {
  final _changes = StreamController<void>.broadcast();
  LicenseStatus _status = LicenseStatus.locked;

  void set(LicenseStatus s) {
    _status = s;
    _changes.add(null);
  }

  @override
  LicenseStatus statusOf(ProFeature feature) =>
      feature == multiStreamingFeature ? _status : LicenseStatus.locked;

  @override
  Stream<void> get changes => _changes.stream;
}

/// A store whose writes fail.
class _ThrowingStore extends MemorySettingsStore {
  @override
  Future<void> write(String key, Object? value) async =>
      throw StateError('disk full');
}

class _Setup {
  _Setup({SettingsStore? store, this.loadingList = false}) {
    db = openTestDb();
    dir = tempDir();
    this.store = store ?? MemorySettingsStore();
    container = _container();
  }

  final bool loadingList;
  late final AppDatabase db;
  late final Directory dir;
  late final SettingsStore store;
  late ProviderContainer container;
  final license = _License();
  final activity = StreamController<PluginActivitySnapshot>.broadcast();

  ProviderContainer _container() => ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      appPathsProvider.overrideWithValue(TestAppPaths.single(dir)),
      licenseServiceProvider.overrideWithValue(license),
      settingsStoreProvider.overrideWithValue(store),
      pluginActivityProvider.overrideWith((ref) => activity.stream),
      if (loadingList)
        installedPluginsProvider.overrideWith((ref) => const Stream.empty()),
    ],
  );

  /// A fresh container over the same database and settings (a restart).
  ProviderContainer restart() {
    container.dispose();
    return container = _container();
  }

  Future<void> install(String slug, {Map<String, Object?>? script}) async {
    final package = packageOf(streamingManifest(script: script), {
      'src/stream.js': 'x',
      'src/home.js': 'x',
    });
    await container
        .read(pluginRowsProvider)
        .installOrRevive(
          repoInstallId(_url, slug),
          draftOf(package, 'v1-1'),
          PluginSource.repo(_url, slug),
        );
  }

  String id(String slug) => repoInstallId(_url, slug);

  /// Reads the sources after the streams delivered.
  Future<OnlineSourcesView> view() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    await until(
      () => !container.read(onlineSourcesProvider).isLoading,
      timeout: const Duration(seconds: 2),
      what: 'the sources to load',
    );
    return container.read(onlineSourcesProvider).requireValue;
  }

  Future<void> dispose() async {
    container.dispose();
    await activity.close();
    await db.close();
    dir.deleteSync(recursive: true);
  }
}

void main() {
  late _Setup s;
  tearDown(() => s.dispose());

  /// Keeps the providers alive like a visible page does.
  void listen([ProviderListenable<Object?>? p]) =>
      s.container.listen(p ?? onlineSourcesProvider, (_, _) {});

  test('Free with one source: it is current and unlocked', () async {
    s = _Setup();
    listen();
    await s.install('a');
    final v = await s.view();
    expect(v.rows.map((r) => r.installId), [s.id('a')]);
    expect(v.currentId, s.id('a'));
    expect(v.rows.single.locked, isFalse);
  });

  test('Free with two sources: both work, current is the oldest', () async {
    s = _Setup();
    listen();
    await s.install('a');
    await s.install('b');
    s.activity.add(const PluginActivitySnapshot());
    final v = await s.view();
    expect(v.lockedIds, isEmpty);
    expect(v.currentId, s.id('a'));
  });

  test(
    'Free with three sources: the third is locked like the store says',
    () async {
      s = _Setup();
      listen();
      await s.install('a');
      await s.install('b');
      await s.install('c');
      s.activity.add(const PluginActivitySnapshot());
      final v = await s.view();
      // The store's rule over the store's inputs: live streaming rows oldest
      // first, missing folders, Free.
      Set<String> storeLocked(Set<String> missing) {
        final rows = s.container.read(installedPluginsProvider).requireValue;
        return lockedStreamingIds(
          unlocked: false,
          liveStreamingIds: [
            for (final r in rows)
              if (r.pluginKind == PluginKind.streaming) r.installId,
          ],
          missingIds: missing,
        );
      }

      expect(v.lockedIds, storeLocked({}));
      expect(v.lockedIds, {s.id('c')});
      for (final id in [s.id('a'), s.id('b'), s.id('c')]) {
        expect(
          s.container.read(onlineSourceLockedProvider(id)),
          storeLocked({}).contains(id),
        );
      }
      s.activity.add(
        PluginActivitySnapshot(missing: {s.id('a'): RestoreAction.download}),
      );
      expect((await s.view()).lockedIds, storeLocked({s.id('a')}));
      expect(storeLocked({s.id('a')}), {s.id('a')});
    },
  );

  test('a license change unlocks and locks rows live', () async {
    s = _Setup();
    listen();
    await s.install('a');
    await s.install('b');
    await s.install('c');
    await s.view();
    s.license.set(LicenseStatus.granted);
    expect((await s.view()).lockedIds, isEmpty);
    s.license.set(LicenseStatus.locked);
    expect((await s.view()).lockedIds, {s.id('c')});
  });

  test('a pick of a locked source under Free is refused', () async {
    s = _Setup();
    listen();
    listen(onlineSourcePrefsProvider);
    await s.install('a');
    await s.install('b');
    await s.install('c');
    await s.store.write('plugins.streamingSlot', [s.id('b'), s.id('a')]);
    final v = await s.view();
    expect(v.currentId, s.id('b'));
    expect(v.lockedIds, {s.id('c')});
    final picked = s.container
        .read(onlineSourcePrefsProvider.notifier)
        .pick(from: v.currentId, to: s.id('c'), now: DateTime(2026, 11, 29, 9));
    await pumpEventQueue();
    expect(picked, isFalse);
    expect(s.container.read(onlineSourcePrefsProvider).usedAtMs, isEmpty);
    expect(s.store.read('plugins.streamingSlot'), [s.id('b'), s.id('a')]);
    expect((await s.view()).currentId, s.id('b'));
  });

  test(
    'under Free a pick of the holder is applied, an unlisted id is not',
    () async {
      s = _Setup();
      listen();
      listen(onlineSourcePrefsProvider);
      await s.install('a');
      await s.install('b');
      await s.install('c');
      await s.view();
      final notifier = s.container.read(onlineSourcePrefsProvider.notifier);
      final now = DateTime(2026, 11, 29, 9);
      expect(notifier.pick(to: 'gone', now: now), isFalse);
      expect(s.store.read('plugins.streamingSlot'), isNull);
      expect(notifier.pick(to: s.id('a'), now: now), isTrue);
      await pumpEventQueue();
      expect(s.store.read('plugins.streamingSlot'), [s.id('a')]);
      expect(s.container.read(onlineSourcePrefsProvider).usedAtMs.keys, {
        s.id('a'),
      });
    },
  );

  test('a source that is gone takes its closed note with it', () async {
    s = _Setup();
    listen();
    listen(onlineSourcePrefsProvider);
    await s.install('a');
    await s.view();
    await s.store.write('online.infoNoteClosed', [s.id('a'), 'gone']);
    s.container.read(onlineSourcePrefsProvider.notifier).togglePin(s.id('a'));
    await pumpEventQueue();
    expect(s.store.read('online.infoNoteClosed'), [s.id('a')]);
  });

  test('a pick under Free is refused while the list is unknown', () async {
    s = _Setup(loadingList: true);
    listen(onlineSourcePrefsProvider);
    final picked = s.container
        .read(onlineSourcePrefsProvider.notifier)
        .pick(to: 'a', now: DateTime(2026, 11, 29));
    expect(picked, isFalse);
    expect(s.store.read('plugins.streamingSlot'), isNull);
    expect(s.container.read(onlineSourcePrefsProvider).usedAtMs, isEmpty);
  });

  test('a pick with Pro stamps the shown source and moves the slot', () async {
    s = _Setup();
    listen();
    listen(onlineSourcePrefsProvider);
    await s.install('a');
    await s.install('b');
    s.license.set(LicenseStatus.granted);
    final v = await s.view();
    final shown = v.currentId;
    final picked = s.container
        .read(onlineSourcePrefsProvider.notifier)
        .pick(from: shown, to: s.id('b'), now: DateTime(2026, 11, 29, 9));
    await pumpEventQueue();
    expect(picked, isTrue);
    expect(s.container.read(onlineSourcePrefsProvider).usedAtMs.keys, {
      s.id('b'),
      ?shown,
    });
    expect(s.store.read('plugins.streamingSlot'), [s.id('b'), ?shown]);
    expect((await s.view()).currentId, s.id('b'));
  });

  test('a pick notifies the recent list once', () async {
    s = _Setup();
    listen();
    listen(onlineSourcePrefsProvider);
    await s.install('a');
    await s.install('b');
    s.activity.add(const PluginActivitySnapshot());
    await s.view();
    final seen = <List<String>>[];
    s.container.listen(streamingSlotPreferenceProvider, (_, next) {
      seen.add(next);
    });
    final picked = s.container
        .read(onlineSourcePrefsProvider.notifier)
        .pick(from: s.id('a'), to: s.id('b'), now: DateTime(2026, 11, 29));
    await pumpEventQueue();
    expect(picked, isTrue);
    expect(seen, [
      [s.id('b'), s.id('a')],
    ]);
  });

  test('switching between two sources never blocks either', () async {
    s = _Setup();
    listen();
    listen(onlineSourcePrefsProvider);
    await s.install('a');
    await s.install('b');
    await s.install('c');
    s.activity.add(const PluginActivitySnapshot());
    final notifier = s.container.read(onlineSourcePrefsProvider.notifier);
    var shown = (await s.view()).currentId;
    expect(shown, s.id('a'));
    for (var i = 0; i < 12; i++) {
      final to = shown == s.id('a') ? s.id('b') : s.id('a');
      expect(
        notifier.pick(from: shown, to: to, now: DateTime(2026, 11, 29, 9, i)),
        isTrue,
        reason: 'switch $i',
      );
      await pumpEventQueue();
      final v = await s.view();
      expect(v.currentId, to, reason: 'switch $i');
      expect(v.lockedIds, {s.id('c')}, reason: 'switch $i');
      shown = v.currentId;
    }
    expect(s.container.read(streamingSlotPreferenceProvider).length, 2);
    // The third never gets in by picking, and never takes a place in the list.
    final before = s.container.read(streamingSlotPreferenceProvider);
    expect(
      notifier.pick(from: shown, to: s.id('c'), now: DateTime(2026, 11, 29)),
      isFalse,
    );
    expect(s.container.read(streamingSlotPreferenceProvider), before);
  });

  test('a locked source being left is not recorded as recent', () async {
    s = _Setup();
    listen();
    listen(onlineSourcePrefsProvider);
    await s.install('a');
    await s.install('b');
    await s.install('c');
    s.activity.add(const PluginActivitySnapshot());
    await s.view();
    final picked = s.container
        .read(onlineSourcePrefsProvider.notifier)
        .pick(from: s.id('c'), to: s.id('b'), now: DateTime(2026, 11, 29));
    await pumpEventQueue();
    expect(picked, isTrue);
    expect(s.container.read(streamingSlotPreferenceProvider), [s.id('b')]);
    final v = await s.view();
    expect(v.lockedIds, {s.id('c')});
    expect(v.currentId, s.id('b'));
  });

  test('working out the current source never writes', () async {
    s = _Setup();
    listen();
    await s.install('a');
    await s.install('b');
    await s.install('c');
    await s.store.write('plugins.streamingSlot', s.id('b'));
    s.activity.add(
      PluginActivitySnapshot(missing: {s.id('b'): RestoreAction.download}),
    );
    var v = await s.view();
    expect(v.currentId, s.id('a'), reason: 'b has no folder, a and c hold');
    var writes = 0;
    final sub = s.store.changes.listen((_) => writes++);
    s.license.set(LicenseStatus.granted);
    v = await s.view();
    await sub.cancel();
    expect(v.currentId, s.id('b'));
    expect(writes, 0);
  });

  test('a bad stored slot value reads as none: the oldest hold', () async {
    for (final bad in <Object>[
      1,
      [1],
      ['x', 2],
    ]) {
      s = _Setup();
      listen();
      await s.install('a');
      await s.install('b');
      await s.install('c');
      await s.store.write('plugins.streamingSlot', bad);
      final v = await s.view();
      expect(v.currentId, s.id('a'), reason: '$bad');
      expect(v.lockedIds, {s.id('c')}, reason: '$bad');
      await s.dispose();
    }
    s = _Setup();
  });

  test('the older single-id slot value is the current source', () async {
    s = _Setup();
    listen();
    await s.install('a');
    await s.install('b');
    await s.install('c');
    await s.store.write('plugins.streamingSlot', s.id('b'));
    final v = await s.view();
    expect(v.currentId, s.id('b'));
    expect(v.lockedIds, {s.id('c')});
  });

  test('the locked set follows the preference like the store rule', () async {
    s = _Setup();
    listen();
    await s.install('a');
    await s.install('b');
    await s.install('c');
    await s.store.write('plugins.streamingSlot', [s.id('c'), s.id('b')]);
    s.activity.add(const PluginActivitySnapshot());
    final v = await s.view();
    final rows = s.container.read(installedPluginsProvider).requireValue;
    expect(
      v.lockedIds,
      lockedStreamingIds(
        unlocked: false,
        liveStreamingIds: [
          for (final r in rows)
            if (r.pluginKind == PluginKind.streaming) r.installId,
        ],
        recent: [s.id('c'), s.id('b')],
      ),
    );
    expect(v.lockedIds, {s.id('a')});
  });

  test('a missing folder moves the slot holder as the store does', () async {
    s = _Setup();
    listen();
    await s.install('a');
    await s.install('b');
    await s.install('c');
    await s.view();
    s.activity.add(const PluginActivitySnapshot());
    expect((await s.view()).currentId, s.id('a'));
    s.activity.add(
      PluginActivitySnapshot(missing: {s.id('a'): RestoreAction.download}),
    );
    final v = await s.view();
    expect(v.currentId, s.id('b'));
    expect(v.lockedIds, {s.id('a')});
  });

  test('a removed install re-resolves the current source', () async {
    s = _Setup();
    listen();
    await s.install('a');
    await s.install('b');
    await s.view();
    s.license.set(LicenseStatus.granted);
    await s.view();
    s.container
        .read(onlineSourcePrefsProvider.notifier)
        .pick(to: s.id('b'), now: DateTime(2026, 11, 29));
    expect((await s.view()).currentId, s.id('b'));
    await s.container.read(pluginRowsProvider).remove(s.id('b'));
    expect((await s.view()).currentId, s.id('a'));
  });

  test('a lock is unknown while the activity loads', () async {
    s = _Setup();
    listen();
    await s.install('a');
    await s.install('b');
    await s.install('c');
    final v = await s.view();
    // No activity event yet: the store would already read c as locked.
    expect(v.lockedIds, {s.id('c')});
    expect(s.container.read(onlineSourceLockedProvider(s.id('c'))), isFalse);
    s.activity.add(const PluginActivitySnapshot());
    await pumpEventQueue();
    expect(s.container.read(onlineSourceLockedProvider(s.id('c'))), isTrue);
    expect(s.container.read(onlineSourceLockedProvider(s.id('b'))), isFalse);
  });

  test('loading passes through and is not locked', () async {
    s = _Setup(loadingList: true);
    listen();
    await Future<void>.delayed(Duration.zero);
    expect(s.container.read(onlineSourcesProvider).isLoading, isTrue);
    expect(s.container.read(currentOnlineSourceProvider), isNull);
    expect(s.container.read(onlineSourceLockedProvider('x')), isFalse);
  });

  test('a read error passes through and is not locked', () async {
    s = _Setup();
    final failing = ProviderContainer(
      overrides: [
        installedPluginsProvider.overrideWith(
          (ref) => Stream.error(StateError('db gone')),
        ),
        pluginStreamingUnlockedProvider.overrideWithValue(false),
        pluginActivityProvider.overrideWith((ref) => const Stream.empty()),
        pluginRowsProvider.overrideWithValue(
          s.container.read(pluginRowsProvider),
        ),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      ],
    );
    addTearDown(failing.dispose);
    failing.listen(onlineSourcesProvider, (_, _) {});
    await pumpEventQueue();
    expect(failing.read(onlineSourcesProvider).hasError, isTrue);
    expect(failing.read(onlineSourceLockedProvider('x')), isFalse);
  });

  test('prune is skipped while the list is loading', () async {
    s = _Setup(loadingList: true);
    listen(onlineSourcePrefsProvider);
    final notifier = s.container.read(onlineSourcePrefsProvider.notifier);
    notifier.togglePin('kept-until-known');
    notifier.pick(to: 'other', now: DateTime(2026, 11, 29));
    final prefs = s.container.read(onlineSourcePrefsProvider);
    expect(prefs.pins, ['kept-until-known']);
  });

  test('prune drops uninstalled ids once the list is known', () async {
    s = _Setup();
    listen();
    listen(onlineSourcePrefsProvider);
    await s.install('a');
    await s.view();
    final notifier = s.container.read(onlineSourcePrefsProvider.notifier);
    notifier.togglePin('uninstalled');
    expect(s.container.read(onlineSourcePrefsProvider).pins, isEmpty);
  });

  test('a broken manifest row is listed and counted for the lock', () async {
    s = _Setup();
    listen();
    await s.install('a');
    await s.install('b');
    await s.db.customStatement(
      "UPDATE plugins SET manifest_json = 'not json', updated_at = updated_at + 5 "
      "WHERE install_id = '${s.id('b')}'",
    );
    await s.view();
    // A raw update may not make drift's stream emit; installing c does.
    await s.install('c');
    await s.install('d');
    final v = await s.view();
    final broken = v.rows.firstWhere((r) => r.installId == s.id('b'));
    expect(broken.broken, isTrue);
    expect(broken.capabilities, isNull);
    expect(v.rows, hasLength(4));
    expect(v.lockedIds, {s.id('c'), s.id('d')});
  });

  test('a settings store that throws is logged, not uncaught', () async {
    s = _Setup(store: _ThrowingStore());
    listen();
    listen(onlineSourcePrefsProvider);
    await s.install('a');
    s.license.set(LicenseStatus.granted);
    await s.view();
    final records = <LogRecord>[];
    final sub = Logger('online_sources').onRecord.listen(records.add);
    addTearDown(sub.cancel);
    await runZonedGuarded(() async {
      s.container
          .read(onlineSourcePrefsProvider.notifier)
          .pick(to: s.id('a'), now: DateTime(2026, 11, 29));
      await pumpEventQueue();
    }, (e, _) => fail('uncaught: $e'));
    expect(s.container.read(streamingSlotPreferenceProvider), [s.id('a')]);
    // One warning per failed write: the prefs and the slot.
    expect(records.where((r) => r.level == Level.WARNING), hasLength(2));
  });

  test('lapse keeps the two last used sources and locks the rest', () async {
    s = _Setup();
    listen();
    listen(onlineSourcePrefsProvider);
    await s.install('a');
    await s.install('b');
    await s.install('c');
    s.license.set(LicenseStatus.granted);
    await s.view();
    final prefs = s.container.read(onlineSourcePrefsProvider.notifier);
    prefs.pick(from: s.id('a'), to: s.id('b'), now: DateTime(2026, 11, 29));
    prefs.pick(from: s.id('b'), to: s.id('c'), now: DateTime(2026, 11, 29, 1));
    expect(s.store.read('plugins.streamingSlot'), [
      s.id('c'),
      s.id('b'),
      s.id('a'),
    ]);
    s.license.set(LicenseStatus.locked);
    final v = await s.view();
    expect(v.currentId, s.id('c'));
    expect(v.lockedIds, {s.id('a')});
  });

  test('a removed preferred source lets the oldest hold the slot', () async {
    s = _Setup();
    listen();
    await s.install('a');
    await s.install('b');
    await s.install('c');
    await s.store.write('plugins.streamingSlot', s.id('b'));
    expect((await s.view()).currentId, s.id('b'));
    await s.container.read(pluginRowsProvider).remove(s.id('b'));
    expect((await s.view()).currentId, s.id('a'));
  });

  test('a pick persists across a new container', () async {
    s = _Setup();
    listen();
    listen(onlineSourcePrefsProvider);
    await s.install('a');
    await s.install('b');
    s.license.set(LicenseStatus.granted);
    await s.view();
    s.container
        .read(onlineSourcePrefsProvider.notifier)
        .pick(from: s.id('a'), to: s.id('b'), now: DateTime(2026, 11, 29));
    await pumpEventQueue();
    s.restart();
    listen();
    final v = await s.view();
    expect(v.currentId, s.id('b'));
    expect(v.rows.last.usedAt, isNotNull);
  });
}
