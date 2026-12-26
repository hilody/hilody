import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/state/browse/offline_tracks_providers.dart';
import 'package:hilody/src/library/ui/playlists/playlist_page.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/playback/state/cloud_account_resolver.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../online/proxy/support/scripted_network_cost.dart';
import '../../../support/async_settle.dart';
import '../../../support/blocked_source_support.dart';
import '../../history/state/fake_history_store.dart';
import '../history/history_page_harness.dart';
import '../playlists/support/playlist_page_support.dart';
import '../playlists/support/playlist_ui_harness.dart';
import '../support/library_harness.dart';

final _en = AppLocalizationsEn();

Future<int> _cloud(
  AppDatabase db,
  int source,
  String title, {
  bool gone = false,
}) async {
  final id = await addTrack(db, source, locator: title, title: title);
  if (gone) {
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(scanError: Value('cloud_gone')),
    );
  }
  return id;
}

void main() {
  test('only the songs that wait for the network, and the kept ones', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final local = await addSource(db);
    final cloud = await addSource(db, kind: 'webdav', name: 'Box');
    final removed = await addSource(db, kind: 'webdav', name: 'Old');
    await (db.update(db.sources)..where((s) => s.id.equals(removed))).write(
      const SourcesCompanion(deletedAt: Value(1)),
    );
    final live = await addSource(
      db,
      kind: SourceKind.plugin,
      root: 'inst-1',
      name: 'Audius',
    );
    final dead = await addSource(
      db,
      kind: SourceKind.plugin,
      root: 'inst-x',
      name: 'Gone',
    );

    await addTrack(db, local, locator: 'local');
    await _cloud(db, removed, 'removed account');
    await _cloud(db, cloud, 'gone', gone: true);
    final plain = await _cloud(db, cloud, 'plain');
    // Lost or hidden: not waiting for the network, so not counted.
    for (final status in [TrackStatus.missing, TrackStatus.hidden]) {
      await addTrack(db, cloud, locator: status, status: status);
    }
    final copied = await _cloud(db, cloud, 'copied');
    final goneCopied = await _cloud(db, cloud, 'gone copied', gone: true);
    final online = await addTrack(
      db,
      live,
      locator: 'p',
      status: TrackStatus.remote,
    );
    await addTrack(db, dead, locator: 'q', status: TrackStatus.remote);

    var reads = 0;
    final cost = ScriptedCost(sync: true);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWith((ref) {
          reads++;
          return db;
        }),
        networkCostProvider.overrideWithValue(cost),
        ...blockedSourceOverrides(),
        cloudAccountResolverProvider.overrideWithValue((_, _) => null),
        cloudSourceBlockProvider.overrideWith(
          (ref, kind) => null as CloudSourceBlock?,
        ),
        isPlayingProvider.overrideWithValue(false),
        localCopiesReadyProvider.overrideWithValue({
          for (final id in [copied, goneCopied])
            id: const LocalCopyFile(fileName: 'f', format: 'mp3'),
        }),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(offlineTracksProvider, (_, _) {});

    expect(sub.read(), isNull);
    expect(reads, 0, reason: 'no query while there is a network');

    cost.current = NetworkCostLevel.offline;
    cost.emit(NetworkCostLevel.offline);
    await until(() => sub.read() != null, what: 'the offline songs');
    expect(sub.read()?.waiting, {TrackId(plain), TrackId(online)});
    expect(sub.read()?.kept, {TrackId(copied), TrackId(goneCopied)});
  });

  testWidgets('the Songs list says how many are dimmed', (tester) async {
    final cost = ScriptedCost(sync: true);
    final copies = <int, LocalCopyFile>{};
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      overrides: [
        networkCostProvider.overrideWithValue(cost),
        cloudAccountResolverProvider.overrideWithValue((_, _) => null),
        cloudSourceBlockProvider.overrideWith(
          (ref, kind) => null as CloudSourceBlock?,
        ),
        localCopiesReadyProvider.overrideWith((ref) => Map.of(copies)),
      ],
    );
    final box = await addSource(h.db, kind: 'webdav', name: 'Box');
    await addTrack(h.db, h.sourceId, locator: 'a', title: 'Local');
    await _cloud(h.db, box, 'One');
    final two = await _cloud(h.db, box, 'Two');
    await h.settle(tester);

    Future<void> emit(NetworkCostLevel level) async {
      cost.current = level;
      cost.emit(level);
      await tester.pump();
      await h.settle(tester);
    }

    expect(find.textContaining('No network'), findsNothing);

    await emit(NetworkCostLevel.offline);
    final note = tester.widget<KInlineNotice>(find.byType(KInlineNotice));
    expect(note.title, _en.onlineOfflineTitle);
    expect(note.message, _en.libraryOfflineNote(2));

    copies[two] = const LocalCopyFile(fileName: 'f', format: 'mp3');
    h.container.invalidate(localCopiesReadyProvider);
    await h.settle(tester);
    expect(find.text(_en.libraryOfflineNoteKept(1, 1)), findsOneWidget);

    await emit(NetworkCostLevel.unmetered);
    expect(find.textContaining('No network'), findsNothing);
  });

  final everySong = offlineTracksProvider.overrideWithValue((
    waiting: {for (var i = 1; i < 10; i++) TrackId(i)},
    kept: <TrackId>{},
  ));

  testWidgets('History counts each listed song once', (tester) async {
    await pumpHistoryPage(
      tester,
      locale: const Locale('en'),
      overrides: [everySong],
      byYear: {
        2026: [
          playAt(1, DateTime(2026, 11, 20, 10), uid: 'a'),
          playAt(1, DateTime(2026, 11, 20, 9), uid: 'b'),
          playAt(2, DateTime(2026, 11, 20, 8), uid: 'c'),
        ],
      },
    );
    expect(
      find.text(_en.libraryOfflineNote(2), skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('a playlist page has the line', (tester) async {
    final h = await PlaylistUiHarness.pump(
      tester,
      textScale: 2,
      pageBuilder: (_, uid) => Scaffold(body: PlaylistPage(uid: uid)),
      overrides: [everySong],
    );
    final uid = await seedTracks(tester, h, ['One', 'Two']);
    unawaited(h.router.push<void>('/playlists/$uid'));
    await settlePlaylistPage(tester);
    expect(find.text(_en.libraryOfflineNote(2)), findsOneWidget);
  });

  test('both sentences, in both languages', () {
    expect(
      _en.libraryOfflineNoteKept(3, 1),
      '3 offline songs still play. '
      '1 online song is dimmed and plays when you’re back online.',
    );
    expect(
      AppLocalizationsVi().libraryOfflineNote(3),
      '3 bài trực tuyến hiện mờ, phát được khi có mạng lại.',
    );
  });
}
