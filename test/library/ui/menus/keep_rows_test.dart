import 'dart:async';

import 'package:flutter/widgets.dart' show BuildContext, Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/ui/menus/menu_loaders.dart';
import 'package:hilody/src/library/ui/menus/menu_layout.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/library/ui/playlists/menu/playlist_menu.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;
import 'package:intl/date_symbol_data_local.dart';

import '../../../database/support/test_db.dart';
import '../../../support/async_settle.dart';
import '../../../support/memory_settings_store.dart';
import '../../browse/support/library_fixture.dart';
import '../playlists/support/playlist_ui_harness.dart';
import 'menu_fixtures.dart';

/// The rows an extension adds to the menus, through every menu that offers
/// them.
class _Port {
  _Port({this.answer, this.locked = false});

  /// Replaces the normal answer (a hang, an error).
  final Future<List<KeepRow>> Function()? answer;
  final bool locked;
  final targets = <KeepTarget>[];
  final locales = <Locale>[];

  LocalCopiesUi get ui => LocalCopiesUi(
    menuRows: (target, locale) {
      targets.add(target);
      locales.add(locale);
      return answer?.call() ?? Future.value([_row(locked: locked)]);
    },
  );
}

typedef _Lib = ({
  AppDatabase db,
  ProviderContainer container,
  TrackInfo cloud,
  TrackInfo subsonic,
  TrackInfo plugin,
  TrackInfo local,
});

KeepRow _row({bool locked = false}) => KeepRow(
  icon: KIcons.download,
  title: 'Keep',
  locked: locked,
  run: (BuildContext _) async {},
);

Future<_Lib> _library(
  _Port? port, {
  TrackRowLoader? loader,
  List<Override> extra = const [],
}) async {
  final db = openTestDb();
  addTearDown(db.close);
  final container = ProviderContainer(
    overrides: [
      extensionRegistryProvider.overrideWithValue(
        ExtensionRegistry()..install(const [OnlineExtension()]),
      ),
      appDatabaseProvider.overrideWithValue(db),
      favoriteTrackIdsProvider.overrideWith((ref) => Stream.value(<TrackId>{})),
      cloudAccountStatesOverride((_) => null),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      if (port != null) localCopiesUiProvider.overrideWithValue(port.ui),
      if (loader != null) trackRowLoaderProvider.overrideWithValue(loader),
      ...extra,
    ],
  );
  addTearDown(container.dispose);
  final nas = await addSource(
    db,
    kind: SourceKind.subsonic,
    uid: 'uid-nha',
    name: 'Nhà',
  );
  final folder = await addSource(db);
  Future<TrackInfo> track(
    String title, {
    required int source,
    String status = TrackStatus.present,
    String? cloudUid,
    RemoteTrackInfo? remote,
  }) async {
    final id = await addLibraryTrack(
      db,
      source: source,
      locator: title,
      album: 'Divide',
      artists: const ['Ed Sheeran'],
      status: status,
    );
    return TrackInfo(
      id: TrackId(id),
      title: title,
      status: status == TrackStatus.remote
          ? TrackAvailability.remote
          : TrackAvailability.present,
      relPath: title,
      cloudSourceUid: cloudUid,
      cloudSourceKind: cloudUid == null ? null : SourceKind.subsonic,
      remote: remote,
    );
  }

  return (
    db: db,
    container: container,
    cloud: await track('Perfect', source: nas, cloudUid: 'uid-nha'),
    subsonic: await track(
      'Dive',
      source: nas,
      status: TrackStatus.remote,
      cloudUid: 'uid-nha',
    ),
    plugin: await track(
      'Happier',
      source: folder,
      status: TrackStatus.remote,
      remote: RemoteTrackInfo(sourceId: folder, installId: 'p', locator: 'e'),
    ),
    local: await track('Eraser', source: folder),
  );
}

Future<MenuSpec> _song(_Lib lib, TrackInfo info) =>
    songMenuSpec(lib.container, env(), info, const MenuOrigin.list());

List<MenuItemSpec> _keep(MenuSpec spec) => [
  for (final group in spec.groups)
    for (final row in group)
      if (row.id == MenuItemId.keepOffline) row,
];

/// Everything of a menu a user sees, to compare two of them.
List<List<String>> _shape(MenuSpec spec) => [
  for (final group in spec.groups)
    [for (final r in group) '${r.id} ${r.title}'],
];

final _albumKey = albumKeyFor(
  album: 'Divide',
  albumArtist: null,
  artists: const ['Ed Sheeran'],
)!;

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  for (final (name, pick) in <(String, TrackInfo Function(_Lib))>[
    ('a cloud song of the library', (l) => l.cloud),
    ('a Subsonic song in remote state', (l) => l.subsonic),
  ]) {
    test('$name gets the row, in the save group, worded for the app', () async {
      final port = _Port();
      final lib = await _library(port);
      final info = pick(lib);
      final spec = await _song(lib, info);
      expect(_keep(spec).single.title, 'Keep');
      expect(_keep(spec).single.active, isTrue);
      expect(port.targets.single.trackIds, [info.id.value]);
      expect(port.targets.single.kind, isNull);
      expect(port.locales.single, const Locale('en'));
      final adapted = withSongPageRows(
        spec,
        l10n: env().l10n,
        kind: MenuKind.queueSong,
        tailGroup: const [
          MenuItemSpec(
            MenuItemId.removeFromQueue,
            icon: KIcons.remove,
            title: 'Remove',
          ),
        ],
      );
      expect(rowOf(adapted, MenuItemId.keepOffline), same(_keep(spec).single));
      if (info.status == TrackAvailability.remote) {
        // This Subsonic fixture has exactly five rows, all on the root page.
        expect(rowIds(adapted.groups), <MenuItemId>[
          .removeFromQueue,
          .library,
          .keepOffline,
          .select,
          .copy,
        ]);
        expect(adapted.advanced, isEmpty);
      } else {
        expect(rowIds(adapted.groups), isNot(contains(MenuItemId.keepOffline)));
        expect(rowIds(adapted.advanced), contains(MenuItemId.keepOffline));
      }
      expect(adapted.tiles, [
        MenuItemId.playThis,
        MenuItemId.playNext,
        MenuItemId.playlist,
      ]);
    });
  }

  test('a local song never reaches the port', () async {
    final port = _Port();
    final lib = await _library(port);
    expect(_keep(await _song(lib, lib.local)), isEmpty);
    expect(port.targets, isEmpty);
  });

  test('a plugin song asks the port, naming its install', () async {
    final port = _Port();
    final lib = await _library(port);
    expect(_keep(await _song(lib, lib.plugin)), hasLength(1));
    expect(port.targets.single.installId, 'p');
    await _song(lib, lib.cloud);
    expect(port.targets.last.installId, isNull);
  });

  test('a locked row is dimmed with the Pro mark', () async {
    final lib = await _library(_Port(locked: true));
    final row = _keep(await _song(lib, lib.cloud)).single;
    expect(row.pro, isTrue);
    expect(row.active, isFalse);
  });

  test('the album and selection menus pass every song to the port', () async {
    final port = _Port();
    final lib = await _library(port);
    final album = await albumMenuSpec(
      lib.container,
      env(),
      _albumKey,
      const MenuOrigin.list(),
    );
    expect(_keep(album), isEmpty);
    expect(
      rowIds(album.advanced).where((id) => id == MenuItemId.keepOffline),
      hasLength(1),
    );
    expect(port.targets.last.kind, 'album');
    expect(port.targets.last.key, _albumKey.encode());
    expect(port.targets.last.title, 'Divide');
    // The album of the library: the cloud song and the local one.
    expect(
      port.targets.last.trackIds,
      unorderedEquals([lib.cloud.id.value, lib.local.id.value]),
    );

    final picked = [lib.local.id, lib.cloud.id];
    lib.container.read(librarySelectionProvider.notifier).selectAll(picked);
    final selection = await selectionMenuSpec(lib.container, env());
    expect(_keep(selection), hasLength(1));
    expect(port.targets.last.kind, isNull);
    expect(port.targets.last.trackIds, [for (final id in picked) id.value]);
  });

  test('a selection of mixed songs without a cloud one never reaches the '
      'port', () async {
    final port = _Port();
    final lib = await _library(port);
    lib.container.read(librarySelectionProvider.notifier).selectAll([
      lib.local.id,
      lib.plugin.id,
    ]);
    expect(_keep(await selectionMenuSpec(lib.container, env())), isEmpty);
    expect(port.targets, isEmpty);
  });

  for (final (name, answer) in <(String, Future<List<KeepRow>> Function())>[
    ('hangs', () => Completer<List<KeepRow>>().future),
    ('fails', () async => throw StateError('no')),
  ]) {
    test('a port that $name leaves the menu open, without the row', () async {
      final lib = await _library(_Port(answer: answer));
      final spec = await songMenuSpec(
        lib.container,
        env(optionalLimit: const Duration(milliseconds: 50)),
        lib.cloud,
        const MenuOrigin.list(),
      );
      expect(_keep(spec), isEmpty);
      expect(spec.groups, isNotEmpty);
    });
  }

  test(
    'without an extension the menus are what they are with no row',
    () async {
      final plain = await _library(null);
      final silent = await _library(_Port(answer: () async => const []));
      expect(
        _shape(await _song(plain, plain.subsonic)),
        _shape(await _song(silent, silent.subsonic)),
      );
      expect(_keep(await _song(plain, plain.cloud)), isEmpty);
    },
  );

  test('without an extension the menus read no track for the rows', () async {
    var reads = 0;
    final lib = await _library(
      null,
      loader: (ids) async {
        reads++;
        return const [];
      },
    );
    await albumMenuSpec(
      lib.container,
      env(),
      _albumKey,
      const MenuOrigin.list(),
    );
    expect(reads, 0);
    lib.container.read(librarySelectionProvider.notifier).selectAll([
      lib.local.id,
      lib.cloud.id,
    ]);
    await selectionMenuSpec(lib.container, env());
    // Its own read, for the header's titles and covers.
    expect(reads, 1);
  });

  test('reading the songs and asking the port share one limit', () async {
    const step = Duration(milliseconds: 300);
    final lib = await _library(
      // reuse-ok: test-real-sleep: simulated-latency: a slow port, beside the slow read below
      _Port(answer: () => Future.delayed(step, () => [_row()])),
      // reuse-ok: test-real-sleep: simulated-latency: a slow read; both together pass the limit
      loader: (ids) => Future.delayed(
        step,
        () => [
          TrackInfo(
            id: ids.first,
            title: 'Perfect',
            status: TrackAvailability.present,
            relPath: 'perfect',
            cloudSourceUid: 'uid-nha',
          ),
        ],
      ),
    );
    final spec = await albumMenuSpec(
      lib.container,
      env(optionalLimit: const Duration(milliseconds: 450)),
      _albumKey,
      const MenuOrigin.list(),
    );
    expect(_keep(spec), isEmpty);
  });

  test('a song menu asks the port while the account is still read', () async {
    final asked = Completer<void>();
    final status = StreamController<CloudSyncStatus>();
    addTearDown(status.close);
    final port = _Port(
      answer: () async {
        asked.complete();
        return const [];
      },
    );
    final lib = await _library(
      port,
      extra: [cloudStatusProvider.overrideWith((ref, uid) => status.stream)],
    );
    final menu = songMenuSpec(
      lib.container,
      env(optionalLimit: const Duration(minutes: 1)),
      lib.cloud,
      const MenuOrigin.list(),
    );
    await asked.future.timeout(const Duration(seconds: 10));
    status.add(const CloudSyncStatus(SyncPhase.idle));
    await menu;
  });

  for (final (name, favorites) in [('playlist', false), ('Favorites', true)]) {
    uiTest('the $name menu shows the row for its cloud songs', (t) async {
      final port = _Port();
      final h = await PlaylistUiHarness.pump(
        t,
        overrides: [localCopiesUiProvider.overrideWithValue(port.ui)],
      );
      final (uid, ids) = (await t.runAsync(() async {
        final db = h.fixture.db;
        final nas = await addSource(
          db,
          kind: SourceKind.webdav,
          uid: 'uid-cloud',
          name: 'Cloud',
        );
        final id = TrackId(
          await addLibraryTrack(db, source: nas, locator: 'perfect'),
        );
        var uid = await h.fixture.repo.createPlaylist(
          name: 'Road Trip',
          tracks: [id],
        );
        if (favorites) {
          await h.fixture.repo.addAllToFavorites(uid);
          uid = 'favorites';
        }
        return (uid, [id.value]);
      }))!;
      unawaited(h.launch(t, (c) => openPlaylistMenu(c, uid, onOwnPage: true)));
      await settleIo(
        t,
        rounds: 4,
        step: const Duration(milliseconds: 100),
        andSettle: true,
      );
      expect(find.text('Keep'), findsNothing);
      await t.tap(find.text('Advanced'));
      await t.pumpAndSettle();
      expect(find.text('Keep'), findsOneWidget);
      expect(port.targets.single.kind, 'playlist');
      expect(port.targets.single.key, uid);
      expect(port.targets.single.trackIds, ids);
    });
  }
}
