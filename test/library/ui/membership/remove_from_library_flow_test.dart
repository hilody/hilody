import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart' hide SavedItems;
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/data/membership/saved_item_writes.dart';
import 'package:hilody/src/library/data/playlists/playlist_entry_writes.dart'
    show purgeRemovedPlaylistEntries, removedEntryGraceMs;
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/domain/membership/library_membership.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/state/track_search_provider.dart';
import 'package:hilody/src/library/ui/membership/remove_from_library_flow.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart' show KDestructiveButton;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';
import '../../browse/support/library_fixture.dart';
import 'membership_invariant.dart';

class _FakeMembership implements LibraryMembership {
  _FakeMembership({
    this.impact,
    this.failAdd = false,
    this.failRemove = false,
    this.failUndo = false,
    this.failMixed = false,
    this.failUndoMixed = false,
  });

  final MembershipImpact? impact;
  final bool failAdd;
  final bool failRemove;
  final bool failUndo;
  final bool failMixed;
  final bool failUndoMixed;
  int undoCalls = 0;

  @override
  Future<RemoteAdd> addRemote(Iterable<TrackId> ids, int now) async {
    if (failAdd) throw StateError('add boom');
    return (added: ids.length, already: 0, notRemote: 0);
  }

  @override
  Future<MembershipImpact> impactOf(Iterable<TrackId> ids) async =>
      impact ??
      MembershipImpact(
        localIds: const {},
        remoteIds: ids.toSet(),
        remoteInLibrary: ids.toSet(),
        favoriteRemote: const {},
        playlistsByTrack: const {},
      );

  @override
  Future<RemoteRemoval> removeRemote(Iterable<TrackId> ids, int now) async {
    if (failRemove) throw StateError('remove boom');
    return RemoteRemoval({for (final id in ids) id: 1000}, const []);
  }

  @override
  Future<ConfirmedRemoval<RemoteRemoval>> removeRemoteConfirmed(
    Iterable<TrackId> ids,
    int now, {
    required MembershipImpact confirmed,
  }) async => RemovalApplied(await removeRemote(ids, now));

  @override
  Future<void> undoRemoteRemoval(RemoteRemoval receipt, int now) async {
    undoCalls++;
    if (failUndo) throw StateError('undo boom');
  }

  @override
  Future<void> commitRemoteRemoval(RemoteRemoval receipt) async {}

  @override
  Future<MembershipRemoval> excludeOrRemove(
    Iterable<TrackId> ids,
    int now,
  ) async {
    if (failMixed) throw StateError('mixed boom');
    final list = ids.toList();
    return (
      local: Exclusion([list.first], now),
      remote: RemoteRemoval({list.last: 1000}, const []),
    );
  }

  @override
  Future<ConfirmedRemoval<MembershipRemoval>> excludeOrRemoveConfirmed(
    Iterable<TrackId> ids,
    int now, {
    required MembershipImpact confirmed,
  }) async => RemovalApplied(await excludeOrRemove(ids, now));

  @override
  Future<void> undoExcludeOrRemove(MembershipRemoval receipt, int now) async {
    undoCalls++;
    if (failUndoMixed) throw StateError('undo mixed boom');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<BuildContext> _pumpHost(
  WidgetTester tester,
  ProviderContainer container, {
  Locale locale = const Locale('en'),
  double textScale = 1.0,
}) async {
  late BuildContext captured;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    ),
  );
  return captured;
}

Future<List<TrackId>> _visibleIds(AppDatabase db) =>
    songIds(db, const SongScope.all(), SortOrder.by(SortCriterion.title), '');

class _StubTrackLookup implements TrackLookup {
  const _StubTrackLookup({this.error});

  final Object? error;

  @override
  Future<({List<TrackHit> visible, List<int> absent})> playableOf(
    List<int> ids,
  ) async {
    if (error != null) throw error!;
    return (visible: const <TrackHit>[], absent: ids);
  }

  @override
  Future<({List<TrackHit> visible, List<int> absent})> visibleOf(
    List<int> ids,
  ) => playableOf(ids);

  @override
  Future<({List<TrackHit> visible, List<int> absent, int newToLibrary})>
  savableOf(List<int> ids) async {
    final r = await playableOf(ids);
    return (visible: r.visible, absent: r.absent, newToLibrary: 0);
  }
}

Future<List<({String uid, String sortKey, int addedAt, int? deletedAt})>>
_playlistEntries(AppDatabase db, int playlistId) async {
  final rows = await db
      .customSelect(
        'SELECT uid, sort_key, added_at, deleted_at FROM playlist_entries '
        'WHERE playlist_id = ? ORDER BY sort_key, uid',
        variables: [Variable.withInt(playlistId)],
      )
      .get();
  return [
    for (final r in rows)
      (
        uid: r.read<String>('uid'),
        sortKey: r.read<String>('sort_key'),
        addedAt: r.read<int>('added_at'),
        deletedAt: r.readNullable<int>('deleted_at'),
      ),
  ];
}

void main() {
  group('removeFromLibraryAndSay with real database', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int remoteSrc;
    late int localSrc;
    late TrackId r1;
    late TrackId r2;
    late TrackId local1;

    setUp(() async {
      db = openTestDb();
      addTearDown(db.close);
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        ],
      );
      addTearDown(container.dispose);
      localSrc = await addSource(db, name: 'Music');
      remoteSrc = await addSource(
        db,
        kind: SourceKind.plugin,
        name: 'Audius',
        root: 'audius',
      );
      r1 = TrackId(
        await addLibraryTrack(
          db,
          source: remoteSrc,
          locator: 'r-1',
          title: 'Blinding Lights',
          artists: ['The Weeknd'],
          album: 'After Hours',
          status: TrackStatus.remote,
        ),
      );
      r2 = TrackId(
        await addLibraryTrack(
          db,
          source: remoteSrc,
          locator: 'r-2',
          title: 'Save Your Tears',
          artists: ['The Weeknd'],
          album: 'After Hours',
          status: TrackStatus.remote,
        ),
      );
      local1 = TrackId(
        await addLibraryTrack(
          db,
          source: localSrc,
          locator: 'l-1.flac',
          title: 'Ocean Eyes',
          artists: ['Billie Eilish'],
          album: 'dont smile at me',
        ),
      );
      await container.read(libraryMembershipProvider).addRemote([r1, r2], 1500);
    });

    testWidgets(
      'single without favorites or playlists uses non-destructive confirm; '
      'cancel changes nothing; confirm removes and Undo restores',
      (tester) async {
        final ctx = await _pumpHost(tester, container);
        container.read(librarySelectionProvider.notifier).selectAll([r1, r2]);

        // Cancel leaves everything untouched.
        final cancelled = removeFromLibraryAndSay(
          ctx,
          [r1],
          singleTitle: 'Blinding Lights',
          now: () => 3000,
        );
        await tester.pumpAndSettle();
        expect(find.text('Remove from library?'), findsOneWidget);
        expect(find.byType(KDestructiveButton), findsNothing);
        expect(find.byType(FilledButton), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await cancelled;
        expect(await _visibleIds(db), containsAll([r1, r2]));
        expect(container.read(librarySelectionProvider).ids, [r1, r2]);
        await expectLibraryMembershipInvariant(db);

        // Confirm removes, drops from selection, shows Undo SnackBar.
        final confirmed = removeFromLibraryAndSay(
          ctx,
          [r1],
          singleTitle: 'Blinding Lights',
          now: () => 3000,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();
        await confirmed;

        expect(await _visibleIds(db), isNot(contains(r1)));
        expect(container.read(librarySelectionProvider).ids, [r2]);
        expect(
          find.text('Removed “Blinding Lights” from library'),
          findsOneWidget,
        );
        expect(find.text('Undo'), findsOneWidget);
        await expectLibraryMembershipInvariant(db);

        // Undo restores membership and original added_at.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(await _visibleIds(db), contains(r1));
        final row = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(r1.value))).getSingle();
        expect(row.addedAt, 1500);
        expect(row.inLibrary, 1);
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'single with favorite, playlist, and saved queue uses destructive '
      'confirm, keeps saved queue, and Undo restores order and favorite',
      (tester) async {
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final pl = await addPlaylist(db, uid: 'pl-1', name: 'Chill');
        await addEntry(
          db,
          pl,
          local1.value,
          sortKey: 'a0',
          uid: 'e-local',
          now: 1100,
        );
        await addEntry(db, pl, r1.value, sortKey: 'a1', uid: 'e-r1', now: 1200);
        await addEntry(db, pl, r2.value, sortKey: 'a2', uid: 'e-r2', now: 1300);
        final queuePl = await addPlaylist(
          db,
          uid: 'q-1',
          kind: PlaylistKind.queue,
        );
        await addEntry(db, queuePl, r1.value, sortKey: 'q0', uid: 'e-queue');

        final ctx = await _pumpHost(tester, container);
        final flow = removeFromLibraryAndSay(
          ctx,
          [r1],
          singleTitle: 'Blinding Lights',
          now: () => 4000,
        );
        await tester.pumpAndSettle();
        expect(find.byType(KDestructiveButton), findsOneWidget);
        expect(
          find.text(
            'It will also be removed from Favorites and playlists, but stays in History.',
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();
        await flow;

        // Favorite & writable playlist entries tombstoned; saved queue intact.
        expect(await _visibleIds(db), isNot(contains(r1)));
        expect(
          (await _playlistEntries(
            db,
            pl,
          )).where((e) => e.deletedAt == null).map((e) => e.uid),
          ['e-local', 'e-r2'],
        );
        expect(
          (await _playlistEntries(
            db,
            queuePl,
          )).where((e) => e.deletedAt == null).map((e) => e.uid),
          ['e-queue'],
        );
        await expectLibraryMembershipInvariant(db);

        // Undo brings back favorite and exact sort_key order and added_at.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(
          (await _playlistEntries(db, pl))
              .where((e) => e.deletedAt == null)
              .map((e) => (e.uid, e.sortKey, e.addedAt)),
          [('e-local', 'a0', 1100), ('e-r1', 'a1', 1200), ('e-r2', 'a2', 1300)],
        );
        final hold = container.listen(favoriteTrackIdsProvider, (_, _) {});
        addTearDown(hold.close);
        expect(
          await container.read(favoriteTrackIdsProvider.future),
          contains(r1),
        );
        final row = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(r1.value))).getSingle();
        expect(row.addedAt, 1500);
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'closing the SnackBar without Undo commits tombstones permanently',
      (tester) async {
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final pl = await addPlaylist(db, uid: 'pl-1', name: 'Chill');
        await addEntry(db, pl, r1.value, sortKey: 'a0', uid: 'e-r1');

        final ctx = await _pumpHost(tester, container);
        final flow = removeFromLibraryAndSay(
          ctx,
          [r1],
          singleTitle: 'Blinding Lights',
          now: () => 4000,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();
        await flow;

        // Tombstone exists while SnackBar is still open.
        expect((await _playlistEntries(db, pl)).map((e) => e.deletedAt), [
          4000,
        ]);

        // Let the SnackBar time out and close without tapping Undo.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));

        expect(await _playlistEntries(db, pl), isEmpty);
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'group removal with 1 song resolves its title and uses the single dialog',
      (tester) async {
        final ctx = await _pumpHost(tester, container);
        final flow = removeFromLibraryAndSay(
          ctx,
          [r1],
          groupName: 'After Hours',
          now: () => 4000,
        );
        await tester.pumpAndSettle();
        expect(find.text('Remove from library?'), findsOneWidget);
        expect(
          find.text('“Blinding Lights” will no longer be in your library.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await flow;
      },
    );

    testWidgets('group removal with many songs shows group body and count', (
      tester,
    ) async {
      final ctx = await _pumpHost(tester, container);
      final flow = removeFromLibraryAndSay(
        ctx,
        [r1, r2],
        groupName: 'After Hours',
        now: () => 4000,
      );
      await tester.pumpAndSettle();
      expect(find.text('Remove 2 songs from library?'), findsOneWidget);
      expect(
        find.text(
          '2 songs from “After Hours” will no longer be in your library.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Remove 2 songs'));
      await tester.pumpAndSettle();
      await flow;

      expect(find.text('Removed 2 songs from library'), findsOneWidget);
      expect(await _visibleIds(db), [local1]);
      await expectLibraryMembershipInvariant(db);
    });

    testWidgets(
      'mixed excludeOrRemoveAndSay hides local, removes remote, supports '
      'Undo, and commits tombstones on close',
      (tester) async {
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final pl = await addPlaylist(db, uid: 'pl-1', name: 'Chill');
        await addEntry(db, pl, r1.value, sortKey: 'a0', uid: 'e-r1', now: 1250);

        final ctx = await _pumpHost(tester, container);
        container.read(librarySelectionProvider.notifier).selectAll([
          local1,
          r1,
        ]);

        final flow = excludeOrRemoveAndSay(ctx, [local1, r1], now: () => 5000);
        await tester.pumpAndSettle();
        expect(find.text('Remove 2 songs from library?'), findsOneWidget);
        expect(find.byType(KDestructiveButton), findsOneWidget);
        await tester.tap(find.text('Remove 2 songs'));
        await tester.pumpAndSettle();
        await flow;

        expect(await _visibleIds(db), [r2]);
        expect(container.read(librarySelectionProvider).ids, isEmpty);
        expect(find.text('Removed 2 songs from the library'), findsOneWidget);
        await expectLibraryMembershipInvariant(db);

        // Undo brings back both local and remote + playlist entry and added_at.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(await _visibleIds(db), containsAll([local1, r1, r2]));
        expect(
          (await _playlistEntries(db, pl))
              .where((e) => e.deletedAt == null)
              .map((e) => (e.uid, e.sortKey, e.addedAt)),
          [('e-r1', 'a0', 1250)],
        );
        await expectLibraryMembershipInvariant(db);

        // Run again and let the SnackBar time out to verify commit.
        final second = excludeOrRemoveAndSay(ctx, [
          local1,
          r1,
        ], now: () => 6000);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove 2 songs'));
        await tester.pumpAndSettle();
        await second;
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        expect(await _playlistEntries(db, pl), isEmpty);
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets('addToLibraryAndSay sets in_library = 1 and shows toast', (
      tester,
    ) async {
      final r3 = TrackId(
        await addLibraryTrack(
          db,
          source: remoteSrc,
          locator: 'r-3',
          title: 'Starboy',
          artists: ['The Weeknd'],
          status: TrackStatus.remote,
        ),
      );
      expect(await _visibleIds(db), isNot(contains(r3)));

      final ctx = await _pumpHost(tester, container);
      await addToLibraryAndSay(ctx, [r3], now: 7000);
      await tester.pumpAndSettle();

      expect(await _visibleIds(db), contains(r3));
      expect(find.text('Added to library'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
      await expectLibraryMembershipInvariant(db);

      // Adding a track that is already in the library shows no toast.
      ScaffoldMessenger.of(ctx).clearSnackBars();
      await tester.pumpAndSettle();
      await addToLibraryAndSay(ctx, [r3], now: 7500);
      await tester.pumpAndSettle();
      expect(find.text('Added to library'), findsNothing);
    });

    testWidgets(
      'single remove re-asks without writing when a favorite arrives while dialog is open',
      (tester) async {
        final ctx = await _pumpHost(tester, container);
        final flow = removeFromLibraryAndSay(
          ctx,
          [r1],
          singleTitle: 'Blinding Lights',
          now: () => 4000,
        );
        await tester.pumpAndSettle();
        expect(find.byType(KDestructiveButton), findsNothing);

        // Favorite arrives while the non-destructive dialog is open.
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final hold = container.listen(favoriteTrackIdsProvider, (_, _) {});
        addTearDown(hold.close);
        expect(
          await container.read(favoriteTrackIdsProvider.future),
          contains(r1),
        );

        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();

        // Must NOT have removed r1 or its favorite; must re-ask destructively.
        expect(await _visibleIds(db), contains(r1));
        expect(
          await container.read(favoriteTrackIdsProvider.future),
          contains(r1),
        );
        expect(find.byType(KDestructiveButton), findsOneWidget);
        expect(
          find.text(
            'It will also be removed from Favorites, but stays in History.',
          ),
          findsOneWidget,
        );

        // Cancelling the second dialog preserves everything.
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await flow;
        expect(await _visibleIds(db), contains(r1));
        expect(
          await container.read(favoriteTrackIdsProvider.future),
          contains(r1),
        );
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'mixed remove re-asks without excluding local or removing remote when playlist loss arrives mid-dialog',
      (tester) async {
        final pl = await addPlaylist(db, uid: 'pl-late', name: 'Late');
        final ctx = await _pumpHost(tester, container);
        final flow = excludeOrRemoveAndSay(ctx, [local1, r1], now: () => 5000);
        await tester.pumpAndSettle();
        expect(find.byType(KDestructiveButton), findsNothing);

        // Playlist entry arrives while the non-destructive mixed dialog is open.
        await addEntry(db, pl, r1.value, sortKey: 'a0', uid: 'e-late');
        await tester.tap(find.text('Remove 2 songs'));
        await tester.pumpAndSettle();

        // Neither local1 nor r1 nor its playlist entry was touched.
        expect(await _visibleIds(db), containsAll([local1, r1]));
        expect(
          (await _playlistEntries(
            db,
            pl,
          )).where((e) => e.deletedAt == null).map((e) => e.uid),
          ['e-late'],
        );
        expect(find.byType(KDestructiveButton), findsOneWidget);

        // Confirming the second (destructive) dialog applies both and Undo restores.
        await tester.tap(find.text('Remove 2 songs'));
        await tester.pumpAndSettle();
        await flow;
        expect(await _visibleIds(db), [r2]);
        await expectLibraryMembershipInvariant(db);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(await _visibleIds(db), containsAll([local1, r1, r2]));
        expect(
          (await _playlistEntries(
            db,
            pl,
          )).where((e) => e.deletedAt == null).map((e) => e.uid),
          ['e-late'],
        );
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'single remove takes tombstone timestamp after confirm so GC after a long dialog does not break Undo',
      (tester) async {
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final pl = await addPlaylist(db, uid: 'pl-long', name: 'Long');
        await addEntry(
          db,
          pl,
          r1.value,
          sortKey: 'a0',
          uid: 'e-long',
          now: 1400,
        );

        var clock = 4000;
        final ctx = await _pumpHost(tester, container);
        final flow = removeFromLibraryAndSay(
          ctx,
          [r1],
          singleTitle: 'Blinding Lights',
          now: () => clock,
        );
        await tester.pumpAndSettle();

        // Dialog stays open for 2 hours before the user confirms.
        clock += 2 * removedEntryGraceMs;
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();
        await flow;

        // GC runs right after confirm with the 1-hour grace cutoff.
        final purged = await purgeRemovedPlaylistEntries(
          db,
          before: clock - removedEntryGraceMs,
        );
        expect(purged, 0);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(await _visibleIds(db), contains(r1));
        expect(
          (await _playlistEntries(
            db,
            pl,
          )).where((e) => e.deletedAt == null).map((e) => (e.uid, e.addedAt)),
          [('e-long', 1400)],
        );
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'mixed remove takes tombstone timestamp after confirm so GC after a long dialog does not break Undo',
      (tester) async {
        final pl = await addPlaylist(db, uid: 'pl-mlong', name: 'Mixed Long');
        await addEntry(
          db,
          pl,
          r1.value,
          sortKey: 'a0',
          uid: 'e-mlong',
          now: 1450,
        );

        var clock = 4000;
        final ctx = await _pumpHost(tester, container);
        final flow = excludeOrRemoveAndSay(ctx, [local1, r1], now: () => clock);
        await tester.pumpAndSettle();

        clock += 2 * removedEntryGraceMs;
        await tester.tap(find.text('Remove 2 songs'));
        await tester.pumpAndSettle();
        await flow;

        final purged = await purgeRemovedPlaylistEntries(
          db,
          before: clock - removedEntryGraceMs,
        );
        expect(purged, 0);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(await _visibleIds(db), containsAll([local1, r1]));
        expect(
          (await _playlistEntries(
            db,
            pl,
          )).where((e) => e.deletedAt == null).map((e) => (e.uid, e.addedAt)),
          [('e-mlong', 1450)],
        );
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'dialog at text scale 2.0 stacks buttons vertically without overflow',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 640);
        addTearDown(tester.view.reset);

        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final ctx = await _pumpHost(
          tester,
          container,
          locale: const Locale('en'),
          textScale: 2.0,
        );
        final flow = removeFromLibraryAndSay(
          ctx,
          [r1],
          singleTitle: 'Blinding Lights',
          now: () => 8000,
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final cancelBox = tester.getRect(find.byType(TextButton));
        final confirmBox = tester.getRect(find.byType(KDestructiveButton));
        expect(confirmBox.top, greaterThan(cancelBox.top));

        await tester.tap(find.byType(TextButton));
        await tester.pumpAndSettle();
        await flow;
      },
    );

    testWidgets(
      'second copy added to the same playlist while dialog is open asks again before removing',
      (tester) async {
        final pl = await addPlaylist(db, uid: 'pl-same', name: 'Chill');
        await addEntry(
          db,
          pl,
          r1.value,
          sortKey: 'a0',
          uid: 'e-same-1',
          now: 1200,
        );

        final ctx = await _pumpHost(tester, container);
        final flow = removeFromLibraryAndSay(
          ctx,
          [r1],
          singleTitle: 'Blinding Lights',
          now: () => 5000,
        );
        await tester.pumpAndSettle();
        expect(find.text('Remove from library?'), findsOneWidget);

        // Add a second copy to the SAME playlist while the dialog is open.
        await addEntry(
          db,
          pl,
          r1.value,
          sortKey: 'a1',
          uid: 'e-same-2',
          now: 1500,
        );

        // First confirm must not write and must re-open the confirmation dialog.
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();
        expect(find.text('Remove from library?'), findsOneWidget);
        expect(await _visibleIds(db), contains(r1));
        expect(
          (await _playlistEntries(
            db,
            pl,
          )).where((e) => e.deletedAt == null).map((e) => e.uid),
          ['e-same-1', 'e-same-2'],
        );

        // Second confirm removes both copies cleanly and Undo restores both.
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();
        await flow;

        expect(await _visibleIds(db), isNot(contains(r1)));
        expect(
          (await _playlistEntries(db, pl)).where((e) => e.deletedAt == null),
          isEmpty,
        );
        await expectLibraryMembershipInvariant(db);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(
          (await _playlistEntries(db, pl))
              .where((e) => e.deletedAt == null)
              .map((e) => (e.uid, e.sortKey, e.addedAt)),
          [('e-same-1', 'a0', 1200), ('e-same-2', 'a1', 1500)],
        );
        await expectLibraryMembershipInvariant(db);
      },
    );
  });

  group('removeFromLibraryAndSay & addToLibraryAndSay errors', () {
    testWidgets('remove failure shows toast and keeps selection', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          libraryMembershipProvider.overrideWithValue(
            _FakeMembership(failRemove: true),
          ),
        ],
      );
      addTearDown(container.dispose);
      final ctx = await _pumpHost(tester, container);
      container.read(librarySelectionProvider.notifier).selectAll([
        const TrackId(1),
      ]);

      final flow = removeFromLibraryAndSay(ctx, const [
        TrackId(1),
      ], singleTitle: 'Blinding Lights');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from library'));
      await tester.pumpAndSettle();
      await flow;

      expect(find.text('Could not remove from library'), findsOneWidget);
      expect(container.read(librarySelectionProvider).ids, [const TrackId(1)]);
    });

    testWidgets('undo failure shows undo-failed toast', (tester) async {
      final fake = _FakeMembership(failUndo: true);
      final container = ProviderContainer(
        overrides: [libraryMembershipProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      final ctx = await _pumpHost(tester, container);

      final flow = removeFromLibraryAndSay(ctx, const [
        TrackId(1),
      ], singleTitle: 'Blinding Lights');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from library'));
      await tester.pumpAndSettle();
      await flow;

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(fake.undoCalls, 1);
      expect(find.text('Could not undo'), findsOneWidget);
    });

    testWidgets('add failure shows add-failed toast', (tester) async {
      final container = ProviderContainer(
        overrides: [
          libraryMembershipProvider.overrideWithValue(
            _FakeMembership(failAdd: true),
          ),
        ],
      );
      addTearDown(container.dispose);
      final ctx = await _pumpHost(tester, container);

      await addToLibraryAndSay(ctx, const [TrackId(1)]);
      await tester.pumpAndSettle();
      expect(find.text('Could not add to library'), findsOneWidget);
    });

    testWidgets('mixed undo failure shows undo-failed toast', (tester) async {
      final fake = _FakeMembership(
        impact: const MembershipImpact(
          localIds: {TrackId(1)},
          remoteIds: {TrackId(2)},
          remoteInLibrary: {TrackId(2)},
          favoriteRemote: {},
          playlistsByTrack: {},
        ),
        failUndoMixed: true,
      );
      final container = ProviderContainer(
        overrides: [libraryMembershipProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      final ctx = await _pumpHost(tester, container);

      final flow = excludeOrRemoveAndSay(ctx, const [TrackId(1), TrackId(2)]);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove 2 songs'));
      await tester.pumpAndSettle();
      await flow;

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(fake.undoCalls, 1);
      expect(find.text('Could not undo'), findsOneWidget);
    });

    testWidgets('mixed removal failure shows error toast', (tester) async {
      final container = ProviderContainer(
        overrides: [
          libraryMembershipProvider.overrideWithValue(
            _FakeMembership(
              impact: const MembershipImpact(
                localIds: {TrackId(1)},
                remoteIds: {TrackId(2)},
                remoteInLibrary: {TrackId(2)},
                favoriteRemote: {},
                playlistsByTrack: {},
              ),
              failMixed: true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final ctx = await _pumpHost(tester, container);

      final flow = excludeOrRemoveAndSay(ctx, const [TrackId(1), TrackId(2)]);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove 2 songs'));
      await tester.pumpAndSettle();
      await flow;

      expect(find.text('Could not remove from the library'), findsOneWidget);
    });

    testWidgets(
      'title lookup error logs warning with type only and falls back; empty result logs no warning',
      (tester) async {
        final records = <LogRecord>[];
        final sub = Logger.root.onRecord.listen((r) {
          if (r.loggerName == 'library.membership') records.add(r);
        });
        addTearDown(sub.cancel);

        // Throwing lookup logs WARNING with type only, no sensitive message.
        final throwingContainer = ProviderContainer(
          overrides: [
            libraryMembershipProvider.overrideWithValue(_FakeMembership()),
            trackLookupProvider.overrideWithValue(
              _StubTrackLookup(
                error: StateError('secret-title /music/private.flac'),
              ),
            ),
          ],
        );
        addTearDown(throwingContainer.dispose);
        final ctx1 = await _pumpHost(tester, throwingContainer);
        final flow1 = removeFromLibraryAndSay(ctx1, const [TrackId(1)]);
        await tester.pumpAndSettle();
        expect(find.text('Remove 1 song from library?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await flow1;

        final warnings = records.where((r) => r.level == Level.WARNING);
        expect(warnings, hasLength(1));
        expect(warnings.single.message, contains('StateError'));
        expect(warnings.single.message, isNot(contains('secret-title')));
        expect(warnings.single.message, isNot(contains('/music/private.flac')));

        // Empty result logs no warning.
        records.clear();
        final emptyContainer = ProviderContainer(
          overrides: [
            libraryMembershipProvider.overrideWithValue(_FakeMembership()),
            trackLookupProvider.overrideWithValue(const _StubTrackLookup()),
          ],
        );
        addTearDown(emptyContainer.dispose);
        final ctx2 = await _pumpHost(tester, emptyContainer);
        final flow2 = removeFromLibraryAndSay(ctx2, const [TrackId(1)]);
        await tester.pumpAndSettle();
        expect(find.text('Remove 1 song from library?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await flow2;

        expect(records.where((r) => r.level == Level.WARNING), isEmpty);
      },
    );

    testWidgets(
      'shows saved-item warning for single song without loss (non-destructive) and tombstones/undoes hold',
      (tester) async {
        final db = openTestDb();
        addTearDown(db.close);
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          ],
        );
        addTearDown(container.dispose);
        final src = await addSource(
          db,
          kind: SourceKind.plugin,
          uid: 'src:audius',
          name: 'Audius',
          root: 'audius',
        );
        final track = TrackId(
          await addLibraryTrack(
            db,
            source: src,
            locator: 'r-1',
            title: 'Bellyache',
            artists: ['Billie Eilish'],
            album: 'dont smile at me',
            status: TrackStatus.remote,
          ),
        );
        await db.transaction(
          () => saveItemWrite(
            db,
            sourceId: src,
            sourceUid: 'src:audius',
            kind: SavedItemKind.album,
            remoteId: 'alb-1',
            snapshot: const SavedItemSnapshot(
              title: 'dont smile at me',
              artistLine: 'Billie Eilish',
              trackCount: 1,
              capped: false,
            ),
            ids: [track],
            complete: true,
            capped: false,
            now: 1000,
            createIfMissing: true,
          ),
        );

        final ctx = await _pumpHost(tester, container);
        final flow = removeFromLibraryAndSay(
          ctx,
          [track],
          singleTitle: 'Bellyache',
          now: () => 2000,
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            'It also leaves the saved album or playlist and won’t be added back automatically.',
          ),
          findsOneWidget,
        );
        expect(find.byType(KDestructiveButton), findsNothing);
        expect(find.byType(FilledButton), findsOneWidget);

        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();
        await flow;
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
        expect(await _visibleIds(db), isNot(contains(track)));
        expect(
          (await db.select(db.savedItemTracks).getSingle()).deletedAt,
          2000,
        );

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
        expect(await _visibleIds(db), contains(track));
        expect(
          (await db.select(db.savedItemTracks).getSingle()).deletedAt,
          isNull,
        );
      },
    );

    testWidgets(
      'dialog re-asks without writing when a first or second saved-item hold arrives while open',
      (tester) async {
        final db = openTestDb();
        addTearDown(db.close);
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          ],
        );
        addTearDown(container.dispose);
        final src = await addSource(
          db,
          kind: SourceKind.plugin,
          uid: 'src:audius',
          name: 'Audius',
          root: 'audius',
        );
        final track = TrackId(
          await addLibraryTrack(
            db,
            source: src,
            locator: 'r-reask',
            title: 'Bellyache',
            artists: ['Billie Eilish'],
            album: 'dont smile at me',
            status: TrackStatus.remote,
          ),
        );
        await container.read(libraryMembershipProvider).addRemote([
          track,
        ], 1000);

        Future<void> saveAlb(String remoteId, int now) => db.transaction(
          () => saveItemWrite(
            db,
            sourceId: src,
            sourceUid: 'src:audius',
            kind: SavedItemKind.album,
            remoteId: remoteId,
            snapshot: const SavedItemSnapshot(
              title: 'dont smile at me',
              artistLine: 'Billie Eilish',
              trackCount: 1,
              capped: false,
            ),
            ids: [track],
            complete: true,
            capped: false,
            now: now,
            createIfMissing: true,
          ),
        );

        final ctx = await _pumpHost(tester, container);
        final flow = removeFromLibraryAndSay(
          ctx,
          [track],
          singleTitle: 'Bellyache',
          now: () => 3000,
        );
        await tester.pumpAndSettle();
        const savedWarning =
            'It also leaves the saved album or playlist and won’t be added back automatically.';
        expect(find.text(savedWarning), findsNothing);

        // First saved item arrives while the dialog is open -> re-asks with warning.
        await saveAlb('alb-1', 1500);
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();
        expect(await _visibleIds(db), contains(track));
        expect(find.text(savedWarning), findsOneWidget);

        // Second saved item holding the SAME song arrives before second confirm -> re-asks again.
        await saveAlb('alb-2', 2000);
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();
        expect(await _visibleIds(db), contains(track));
        expect(find.text('Remove from library?'), findsOneWidget);
        expect(
          (await (db.select(
            db.savedItemTracks,
          )..where((r) => r.deletedAt.isNull())).get()),
          hasLength(2),
        );

        // Confirming the third dialog removes the track and tombstones both holds.
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();
        await flow;
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
        expect(await _visibleIds(db), isNot(contains(track)));
        final tombstoned = await db.select(db.savedItemTracks).get();
        expect(tombstoned, hasLength(2));
        expect(tombstoned.every((r) => r.deletedAt == 3000), isTrue);

        // Undo brings back the track and both holds.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
        expect(await _visibleIds(db), contains(track));
        final revived = await db.select(db.savedItemTracks).get();
        expect(revived.every((r) => r.deletedAt == null), isTrue);
      },
    );

    testWidgets(
      'shows merged saved-item warning for single song with loss, group, and at text scale 2.0',
      (tester) async {
        final fakeSingle = _FakeMembership(
          impact: const MembershipImpact(
            localIds: {},
            remoteIds: {TrackId(1)},
            remoteInLibrary: {TrackId(1)},
            favoriteRemote: {TrackId(1)},
            playlistsByTrack: {
              TrackId(1): [(uid: 'p1', name: 'Chill Pop')],
            },
            savedHeld: {TrackId(1)},
          ),
        );
        final container1 = ProviderContainer(
          overrides: [libraryMembershipProvider.overrideWithValue(fakeSingle)],
        );
        addTearDown(container1.dispose);
        final ctx1 = await _pumpHost(tester, container1, textScale: 2.0);
        final flow1 = removeFromLibraryAndSay(ctx1, const [
          TrackId(1),
        ], singleTitle: 'Blinding Lights');
        await tester.pumpAndSettle();

        expect(
          find.text(
            'It will also be removed from Favorites and playlists, but stays in History, and leaves the saved album or playlist (won’t be added back automatically).',
          ),
          findsOneWidget,
        );
        expect(find.byType(KDestructiveButton), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await flow1;

        final fakeGroup = _FakeMembership(
          impact: const MembershipImpact(
            localIds: {},
            remoteIds: {TrackId(1), TrackId(2)},
            remoteInLibrary: {TrackId(1), TrackId(2)},
            favoriteRemote: {TrackId(1)},
            playlistsByTrack: {},
            savedHeld: {TrackId(1), TrackId(2)},
          ),
        );
        final container2 = ProviderContainer(
          overrides: [libraryMembershipProvider.overrideWithValue(fakeGroup)],
        );
        addTearDown(container2.dispose);
        final ctx2 = await _pumpHost(tester, container2);
        final flow2 = removeFromLibraryAndSay(ctx2, const [
          TrackId(1),
          TrackId(2),
        ], groupName: 'After Hours');
        await tester.pumpAndSettle();
        expect(
          find.text(
            '1 song will also be removed from Favorites; it stays in History, and 2 songs leave saved albums or playlists (won’t be added back automatically).',
          ),
          findsOneWidget,
        );
        expect(find.byType(KDestructiveButton), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await flow2;

        final fakeMixed = _FakeMembership(
          impact: const MembershipImpact(
            localIds: {TrackId(1)},
            remoteIds: {TrackId(2)},
            remoteInLibrary: {TrackId(2)},
            favoriteRemote: {},
            playlistsByTrack: {},
            savedHeld: {TrackId(2)},
          ),
        );
        final container3 = ProviderContainer(
          overrides: [libraryMembershipProvider.overrideWithValue(fakeMixed)],
        );
        addTearDown(container3.dispose);
        final ctx3 = await _pumpHost(tester, container3);
        final flow3 = excludeOrRemoveAndSay(ctx3, const [
          TrackId(1),
          TrackId(2),
        ]);
        await tester.pumpAndSettle();
        expect(
          find.text(
            '1 online song will be removed from your library. 1 song also leaves a saved album or playlist and won’t be added back automatically.',
          ),
          findsOneWidget,
        );
        expect(find.byType(KDestructiveButton), findsNothing);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await flow3;
      },
    );
  });
}
