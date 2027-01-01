import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/online/data/run/install_run_queue.dart';
import 'package:hilody/src/online/data/run/online_browse_client.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/domain/source/source_list.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/source/online_sources_provider.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_store.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../database/support/test_db.dart';
import '../../lyrics/support/fake_plugin_runner.dart';
import '../../plugins/data/store_test_support.dart';
import '../tracks/tracks_test_support.dart';

/// The sources view the test sets by hand.
class _View extends Notifier<AsyncValue<OnlineSourcesView>> {
  @override
  AsyncValue<OnlineSourcesView> build() => const AsyncLoading();

  void set(AsyncValue<OnlineSourcesView> value) => state = value;
}

final _viewProvider = NotifierProvider<_View, AsyncValue<OnlineSourcesView>>(
  _View.new,
);

SourceRowData _row(String id, {bool locked = false, String name = 'Source'}) =>
    SourceRowData(
      installId: id,
      name: name,
      capabilities: null,
      locked: locked,
      pinned: false,
      usedAt: null,
      isCurrent: false,
      broken: false,
    );

AsyncValue<OnlineSourcesView> _view(List<SourceRowData> rows) =>
    AsyncData(OnlineSourcesView(rows: rows, currentId: null, unlocked: true));

void main() {
  late AppDatabase db;
  late PluginRows rows;
  late ProviderContainer container;
  late StreamController<PluginActivitySnapshot> activity;
  final id = testInstallId();

  Future<void> start({bool loadingList = false}) async {
    final live = await rows.live();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        pluginRowsProvider.overrideWithValue(rows),
        pluginConfigStoreProvider.overrideWithValue(
          PluginConfigStore(db, rows),
        ),
        pluginRunnerProvider.overrideWithValue(FakePluginRunner()),
        installedPluginsProvider.overrideWith(
          (ref) => loadingList ? const Stream.empty() : Stream.value(live),
        ),
        pluginActivityProvider.overrideWith((ref) => activity.stream),
        onlineSourcesProvider.overrideWith((ref) => ref.watch(_viewProvider)),
      ],
    );
    addTearDown(container.dispose);
    container.listen(installedPluginsProvider, (_, _) {});
    container.listen(pluginActivityProvider, (_, _) {});
    await pumpEventQueue();
  }

  SourceScripts scripts([String? installId]) =>
      container.read(onlineSourceScriptsProvider(installId ?? id));

  void known([List<SourceRowData>? list]) {
    activity.add(const PluginActivitySnapshot());
    container.read(_viewProvider.notifier).set(_view(list ?? [_row(id)]));
  }

  setUp(() {
    db = openTestDb();
    rows = PluginRows(db);
    activity = StreamController<PluginActivitySnapshot>.broadcast();
  });
  tearDown(() async {
    await activity.close();
    await db.close();
  });

  test(
    'ready with the declared scripts once the lock state is known',
    () async {
      await installStreaming(rows);
      await start();
      known();
      await pumpEventQueue();
      final ready = scripts() as SourceReady;
      expect(ready.scripts.installId, id);
      expect(ready.scripts.keyToFile['music.search'], 'search.js');
      expect(ready.scripts.keyToFile['music.stream'], isNotNull);
    },
  );

  test('loading while the activity or the sources view load', () async {
    await installStreaming(rows);
    await start();
    expect(scripts(), isA<SourceScriptsLoading>());
    activity.add(const PluginActivitySnapshot());
    await pumpEventQueue();
    expect(scripts(), isA<SourceScriptsLoading>());
    container.read(_viewProvider.notifier).set(_view([_row(id, locked: true)]));
    await pumpEventQueue();
    expect(scripts(), isA<SourceLocked>());
  });

  test('loading while the installs list loads', () async {
    await installStreaming(rows);
    await start(loadingList: true);
    known();
    await pumpEventQueue();
    expect(scripts(), isA<SourceScriptsLoading>());
  });

  test('a locked install gives no scripts', () async {
    await installStreaming(rows);
    await start();
    known([_row(id, locked: true)]);
    await pumpEventQueue();
    expect(scripts(), isA<SourceLocked>());
  });

  test('a lock state that failed to load is unreadable (closed)', () async {
    await installStreaming(rows);
    await start();
    activity.addError(StateError('db'));
    container.read(_viewProvider.notifier).set(_view([_row(id)]));
    await pumpEventQueue();
    expect(scripts(), isA<SourceUnreadable>());
  });

  test('a sources view in error is unreadable (closed)', () async {
    await installStreaming(rows);
    await start();
    activity.add(const PluginActivitySnapshot());
    container
        .read(_viewProvider.notifier)
        .set(AsyncError(StateError('db'), StackTrace.empty));
    await pumpEventQueue();
    expect(scripts(), isA<SourceUnreadable>());
  });

  test('a lyrics plugin and an unknown id are not installed', () async {
    final lyrics = testInstallId(2);
    await rows.installOrRevive(
      lyrics,
      draftOf(packageOf()),
      const PluginSource.file('lyrics.zip'),
    );
    await start();
    known();
    await pumpEventQueue();
    expect(scripts(lyrics), isA<SourceNotInstalled>());
    expect(scripts(testInstallId(9)), isA<SourceNotInstalled>());
  });

  test('a manifest that no longer parses is unreadable', () async {
    await installStreaming(rows);
    await db.customStatement(
      "UPDATE plugins SET manifest_json = '{oops' WHERE install_id = ?",
      [id],
    );
    await start();
    known();
    await pumpEventQueue();
    expect(scripts(), isA<SourceUnreadable>());
  });

  test('an unrelated row changing does not notify', () async {
    await installStreaming(rows);
    await start();
    known([_row(id), _row('other')]);
    await pumpEventQueue();
    var notified = 0;
    container.listen(onlineSourceScriptsProvider(id), (_, _) => notified++);
    container
        .read(_viewProvider.notifier)
        .set(_view([_row(id), _row('other', name: 'Renamed')]));
    await pumpEventQueue();
    expect(notified, 0);
    expect(scripts(), isA<SourceReady>());
  });

  test(
    'the clients share one queue and are built from the overrides',
    () async {
      await start();
      expect(container.read(onlineRunQueueProvider), isA<InstallRunQueue>());
      expect(
        container.read(onlineBrowseClientProvider),
        isA<OnlineBrowseClient>(),
      );
    },
  );

  test('ready scripts equal a hand-built value', () async {
    await installStreaming(rows);
    await start();
    known();
    await pumpEventQueue();
    final ready = scripts() as SourceReady;
    expect(ready, SourceReady(DeclaredScripts(id, ready.scripts.keyToFile)));
  });
}
