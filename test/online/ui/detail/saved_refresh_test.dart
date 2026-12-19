import 'dart:convert' show jsonDecode;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/data/membership/saved_item_store.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart';
import 'package:hilody/src/online/domain/paging/card_page_merge.dart'
    show maxPagedRows;
import 'package:hilody/src/online/state/detail/online_detail_controller.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/ui/detail/detail_page.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart'
    show pluginSourceAccount;
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:hilody_ui/hilody_ui.dart' show buildHilodyTheme;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../library/ui/membership/membership_invariant.dart';
import '../../../plugins/data/store_test_support.dart' show testInstallId;
import '../../../support/memory_settings_store.dart';
import '../../state/browse/browse_fixtures.dart' show browseKey;
import '../../state/browse/browse_test_support.dart' show settle, testScripts;
import '../../tracks/tracks_test_support.dart'
    show configOf, installStreaming, storageOf;
import '../online_ui_support.dart' show sourceId, testConfigStatus;
import 'detail_support.dart';

class _RecordingRefreshWriter implements OnlineTrackWriter {
  final calls =
      <
        ({
          String installId,
          String kind,
          String remoteId,
          SavedItemSnapshot snapshot,
          List<String> cardIds,
          bool complete,
          bool capped,
        })
      >[];
  Object? failure;

  @override
  Future<SavedItemSave?> refreshSavedItem(
    String installId, {
    required String kind,
    required String remoteId,
    required SavedItemSnapshot snapshot,
    required List<OnlineCard> cards,
    required bool complete,
    required bool capped,
  }) async {
    calls.add((
      installId: installId,
      kind: kind,
      remoteId: remoteId,
      snapshot: snapshot,
      cardIds: [for (final c in cards) c.id],
      complete: complete,
      capped: capped,
    ));
    if (failure != null) throw failure!;
    return (added: 0, already: cards.length, capped: capped);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _albumHead = DetailHeader(
  title: 'After Hours',
  artists: [CardRef(id: 'ar1', name: 'The Weeknd')],
  year: 2020,
  trackCount: 3,
);

const _playlistHead = DetailHeader(
  title: "Today's Top Hits",
  artists: [CardRef(id: 'cur1', name: 'Curator')],
);

void main() {
  testWidgets(
    'album page triggers refreshSavedItem once on complete first load',
    (tester) async {
      final writer = _RecordingRefreshWriter();
      final h = await pumpDetail(
        tester,
        kind: OnlineCardKind.album,
        id: 'alb-1',
        overrides: [onlineTrackWriterProvider.overrideWithValue(writer)],
      );
      await h.answer(
        tester,
        answerWith(head: _albumHead, tracks: [albumSong(0), albumSong(1)]),
      );
      await tester.pumpAndSettle();

      expect(writer.calls, hasLength(1));
      final call = writer.calls.single;
      expect(call.installId, sourceId);
      expect(call.kind, SavedItemKind.album);
      expect(call.remoteId, 'alb-1');
      expect(call.cardIds, ['t0', 't1']);
      expect(call.complete, isTrue);
      expect(call.capped, isFalse);
      expect(call.snapshot.title, 'After Hours');
      expect(call.snapshot.artistLine, 'The Weeknd');
      expect(call.snapshot.year, 2020);
      expect(call.snapshot.trackCount, 2);
    },
  );

  testWidgets(
    'paged playlist refreshes on first load (complete=false), skips middle pages, refreshes once more when complete',
    (tester) async {
      final writer = _RecordingRefreshWriter();
      final h = await pumpDetail(
        tester,
        kind: OnlineCardKind.playlist,
        id: 'pl-1',
        capabilities: allPages,
        overrides: [onlineTrackWriterProvider.overrideWithValue(writer)],
      );

      // Page 1 (next: 'p2'): first refresh with complete=false.
      await h.answer(
        tester,
        answerWith(
          head: _playlistHead,
          tracks: [albumSong(0), albumSong(1)],
          next: 'p2',
        ),
      );
      await tester.pumpAndSettle();
      expect(writer.calls, hasLength(1));
      expect(writer.calls.single.kind, SavedItemKind.playlistRemote);
      expect(writer.calls.single.cardIds, ['t0', 't1']);
      expect(writer.calls.single.complete, isFalse);

      // Page 2 (next: 'p3'): intermediate page does NOT refresh.
      final key = (
        browse: browseKey,
        kind: OnlineCardKind.playlist,
        id: 'pl-1',
      );
      h.container.read(onlineDetailProvider(key).notifier).loadMore();
      await h.answer(
        tester,
        answerWith(head: _playlistHead, tracks: [albumSong(2)], next: 'p3'),
      );
      await tester.pumpAndSettle();
      expect(writer.calls, hasLength(1));

      // Page 3 (next: null): second and final refresh with complete=true.
      h.container.read(onlineDetailProvider(key).notifier).loadMore();
      await h.answer(
        tester,
        answerWith(head: _playlistHead, tracks: [albumSong(3)]),
      );
      await tester.pumpAndSettle();
      expect(writer.calls, hasLength(2));
      expect(writer.calls.last.cardIds, ['t0', 't1', 't2', 't3']);
      expect(writer.calls.last.complete, isTrue);
      expect(writer.calls.last.capped, isFalse);
    },
  );

  testWidgets(
    'single or final page with more than 1000 tracks refreshes with capped=true and complete=false',
    (tester) async {
      final writer = _RecordingRefreshWriter();
      final h = await pumpDetail(
        tester,
        kind: OnlineCardKind.playlist,
        id: 'pl-overcap',
        capabilities: allPages,
        overrides: [onlineTrackWriterProvider.overrideWithValue(writer)],
      );
      await h.answer(
        tester,
        answerWith(
          head: _playlistHead,
          tracks: [for (var i = 0; i < maxPagedRows + 5; i++) albumSong(i)],
        ),
      );
      await tester.pumpAndSettle();

      expect(writer.calls, hasLength(1));
      final call = writer.calls.single;
      expect(call.cardIds, hasLength(maxPagedRows));
      expect(call.capped, isTrue);
      expect(call.complete, isFalse);
      expect(call.snapshot.capped, isTrue);
      expect(call.snapshot.trackCount, maxPagedRows);
    },
  );

  testWidgets(
    'real DB: saved page refreshes new songs without dropping on partial list; unsaved writes nothing',
    (tester) async {
      late AppDatabase db;
      late PluginRows rows;
      late String installId;
      late PluginRow pluginRow;
      late OnlineTrackWriter writer;
      await tester.runAsync(() async {
        db = openTestDb();
        rows = PluginRows(db, clock: () => 1000);
        installId = testInstallId();
        pluginRow = await installStreaming(rows, installId: installId);
        writer = OnlineTrackWriter(
          db,
          rows,
          configOf(db, rows),
          storageOf(db),
          now: () => 2000,
        );
      });
      addTearDown(db.close);

      Future<({FakeDetailBrowse client, ProviderContainer container})> openPage(
        OnlineCardKind kind,
        String remoteId,
      ) async {
        final client = FakeDetailBrowse();
        final container = ProviderContainer(
          retry: (_, _) => null,
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            pluginRowsProvider.overrideWithValue(rows),
            installedPluginProvider(installId)
                .overrideWithValue(AsyncData(pluginRow)),
            installedPluginsProvider.overrideWith(
              (ref) => Stream.value([pluginRow]),
            ),
            pluginConfigStatusProvider.overrideWith(
              (ref, id) => ref.watch(testConfigStatus),
            ),
            onlineTrackWriterProvider.overrideWithValue(writer),
            onlineBrowseClientProvider.overrideWithValue(client),
            onlineSourceScriptsProvider(installId)
                .overrideWith((ref) => ref.watch(testScripts)),
            onlineCapabilitiesProvider(installId).overrideWithValue(
              const OnlineCapabilities(
                album: true,
                artist: true,
                playlist: true,
              ),
            ),
            nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            pluginActivityProvider.overrideWith(
              (ref) => Stream.value(const PluginActivitySnapshot()),
            ),
            pluginStreamingUnlockedProvider.overrideWithValue(true),
            pluginIconProvider.overrideWith((ref, id) async => null),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: OnlineDetailPage(
                  installId: installId,
                  id: remoteId,
                  kind: kind,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        for (var i = 0; i < 10 && client.details.isEmpty; i++) {
          await tester.pump();
        }
        return (client: client, container: container);
      }

      // 1) Unsaved album opened: refreshSavedItem writes zero track rows.
      final unsaved = await openPage(OnlineCardKind.album, 'alb-unsaved');
      unsaved.client.details.single.answer(
        answerWith(head: _albumHead, tracks: [albumSong(0), albumSong(1)]),
      );
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(
        await tester.runAsync(
          () => db.customSelect('SELECT id FROM tracks').get(),
        ),
        isEmpty,
      );

      // 2) Save a capped paged playlist (trackCount=1000, capped=true), then
      //    open its page returning page 1 [t0, t2] with next='p2'.
      await tester.runAsync(
        () => writer.saveItem(
          installId,
          kind: SavedItemKind.playlistRemote,
          remoteId: 'pl-saved',
          snapshot: const SavedItemSnapshot(
            title: "Today's Top Hits",
            artistLine: 'Curator',
            trackCount: maxPagedRows,
            capped: true,
          ),
          cards: [albumSong(0), albumSong(1)],
          complete: false,
          capped: true,
        ),
      );

      final saved = await openPage(OnlineCardKind.playlist, 'pl-saved');
      saved.client.details.single.answer(
        answerWith(
          head: _playlistHead,
          tracks: [albumSong(0), albumSong(2)],
          next: 'p2',
        ),
      );
      await tester.runAsync(settle);
      await tester.pumpAndSettle();

      // Partial load: t2 added to Library, t1 is NOT dropped, and saved
      // trackCount / capped stay 1000 / true instead of page 1's 2 / false.
      final visible = (await tester.runAsync(
        () => songIds(
          db,
          const AllSongs(),
          SortOrder.by(SortCriterion.title),
          '',
        ),
      ))!;
      expect(visible, hasLength(3));
      final srcUid = sourceUidForRemote(
        SourceKind.plugin,
        pluginSourceAccount(pluginRow),
        installId,
      );
      final plSavedUid = savedItemUid(
        srcUid,
        SavedItemKind.playlistRemote,
        'pl-saved',
      );
      final afterPage1Snap = SavedItemSnapshot.fromJson(
        jsonDecode(
          (await tester.runAsync(
            () => db
                .customSelect(
                  'SELECT snapshot_json FROM saved_items WHERE uid = ?',
                  variables: [Variable.withString(plSavedUid)],
                )
                .getSingle(),
          ))!.read<String>('snapshot_json'),
        ) as Map<String, Object?>,
      );
      expect(afterPage1Snap.trackCount, maxPagedRows);
      expect(afterPage1Snap.capped, isTrue);

      final heldRows = (await tester.runAsync(
        () => db
            .customSelect(
              'SELECT t.locator FROM saved_item_tracks sit '
              'JOIN saved_items si ON si.id = sit.saved_item_id '
              'JOIN tracks t ON t.id = sit.track_id '
              'WHERE si.uid = ? AND sit.deleted_at IS NULL',
              variables: [Variable.withString(plSavedUid)],
            )
            .get(),
      ))!;
      expect(
        heldRows.map((r) => r.read<String>('locator')),
        unorderedEquals(['t0', 't1', 't2']),
      );

      // Loading the final page (next: null) completes the refresh and updates
      // trackCount and capped to the complete totals.
      final savedKey = (
        browse: (
          installId: installId,
          installedAt: pluginRow.installedAt,
          packageSha256: pluginRow.packageSha256,
        ),
        kind: OnlineCardKind.playlist,
        id: 'pl-saved',
      );
      saved.container.read(onlineDetailProvider(savedKey).notifier).loadMore();
      await tester.pump();
      saved.client.details.last.answer(
        answerWith(head: _playlistHead, tracks: [albumSong(3)]),
      );
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      final afterCompleteSnap = SavedItemSnapshot.fromJson(
        jsonDecode(
          (await tester.runAsync(
            () => db
                .customSelect(
                  'SELECT snapshot_json FROM saved_items WHERE uid = ?',
                  variables: [Variable.withString(plSavedUid)],
                )
                .getSingle(),
          ))!.read<String>('snapshot_json'),
        ) as Map<String, Object?>,
      );
      expect(afterCompleteSnap.trackCount, 3);
      expect(afterCompleteSnap.capped, isFalse);

      // 3) Refresh during an un-save Undo window (tombstoned saved_items row)
      //    writes nothing and does not revive the item.
      final store = SavedItemStore(db);
      final undoRef = (
        sourceUid: srcUid,
        kind: SavedItemKind.playlistRemote,
        remoteId: 'pl-undo',
      );
      await tester.runAsync(
        () => writer.saveItem(
          installId,
          kind: undoRef.kind,
          remoteId: undoRef.remoteId,
          snapshot: const SavedItemSnapshot(
            title: 'Undo Mix',
            artistLine: 'Curator',
            trackCount: 1,
            capped: false,
          ),
          cards: [albumSong(10)],
          complete: true,
          capped: false,
        ),
      );
      final receipt = await tester.runAsync(() => store.unsave(undoRef, 2500));
      expect(receipt, isNotNull);

      final undoPage = await openPage(OnlineCardKind.playlist, 'pl-undo');
      undoPage.client.details.single.answer(
        answerWith(head: _playlistHead, tracks: [albumSong(10), albumSong(11)]),
      );
      await tester.runAsync(settle);
      await tester.pumpAndSettle();

      // New song t11 was NOT written and t10 stays out of Library.
      final undoTracks = (await tester.runAsync(
        () => db
            .customSelect(
              "SELECT locator, in_library FROM tracks WHERE locator IN ('t10', 't11')",
            )
            .get(),
      ))!;
      expect(
        undoTracks.map(
          (r) => (r.read<String>('locator'), r.read<int>('in_library')),
        ),
        [('t10', 0)],
      );
      final undoRow = (await tester.runAsync(
        () => db
            .customSelect(
              'SELECT deleted_at FROM saved_items WHERE uid = ?',
              variables: [
                Variable.withString(
                  savedItemUid(srcUid, undoRef.kind, undoRef.remoteId),
                ),
              ],
            )
            .getSingle(),
      ))!;
      expect(undoRow.readNullable<int>('deleted_at'), 2500);
      expect(
        await tester.runAsync(
          () => store.savedRemoteIds(srcUid, undoRef.kind, [undoRef.remoteId]),
        ),
        isEmpty,
      );

      await tester.runAsync(() async {
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
      });
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets('artist page never triggers refreshSavedItem', (tester) async {
    final writer = _RecordingRefreshWriter();
    final h = await pumpDetail(
      tester,
      kind: OnlineCardKind.artist,
      id: 'ar-1',
      overrides: [onlineTrackWriterProvider.overrideWithValue(writer)],
    );
    await h.answer(
      tester,
      answerWith(
        head: const DetailHeader(title: 'The Weeknd'),
        tracks: [albumSong(0)],
      ),
    );
    await tester.pumpAndSettle();

    expect(writer.calls, isEmpty);
  });

  testWidgets(
    'refresh failure is swallowed and logged by type only without crashing page',
    (tester) async {
      final writer = _RecordingRefreshWriter()
        ..failure = StateError('sensitive https://secret.example/token');
      final records = <LogRecord>[];
      final sub = Logger('online.detail').onRecord.listen(records.add);
      addTearDown(sub.cancel);

      final h = await pumpDetail(
        tester,
        kind: OnlineCardKind.album,
        id: 'alb-err',
        overrides: [onlineTrackWriterProvider.overrideWithValue(writer)],
      );
      await h.answer(
        tester,
        answerWith(head: _albumHead, tracks: [albumSong(0)]),
      );
      await tester.pumpAndSettle();

      expect(find.text('After Hours'), findsOneWidget);
      expect(
        records.any(
          (r) =>
              r.message.contains('StateError') &&
              !r.message.contains('secret.example'),
        ),
        isTrue,
      );
    },
  );
}
