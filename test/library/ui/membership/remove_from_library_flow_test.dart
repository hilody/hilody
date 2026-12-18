import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/domain/membership/library_membership.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/ui/membership/remove_from_library_flow.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart' show KDestructiveButton;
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

Future<List<({String uid, String sortKey, int? deletedAt})>> _playlistEntries(
  AppDatabase db,
  int playlistId,
) async {
  final rows = await db
      .customSelect(
        'SELECT uid, sort_key, deleted_at FROM playlist_entries '
        'WHERE playlist_id = ? ORDER BY sort_key, uid',
        variables: [Variable.withInt(playlistId)],
      )
      .get();
  return [
    for (final r in rows)
      (
        uid: r.read<String>('uid'),
        sortKey: r.read<String>('sort_key'),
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
          now: 3000,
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
          now: 3000,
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
        await addEntry(db, pl, local1.value, sortKey: 'a0', uid: 'e-local');
        await addEntry(db, pl, r1.value, sortKey: 'a1', uid: 'e-r1');
        await addEntry(db, pl, r2.value, sortKey: 'a2', uid: 'e-r2');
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
          now: 4000,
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

        // Undo brings back favorite and exact sort_key order.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(
          (await _playlistEntries(
            db,
            pl,
          )).where((e) => e.deletedAt == null).map((e) => (e.uid, e.sortKey)),
          [('e-local', 'a0'), ('e-r1', 'a1'), ('e-r2', 'a2')],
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
          now: 4000,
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
          now: 4000,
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
        now: 4000,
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
        await addEntry(db, pl, r1.value, sortKey: 'a0', uid: 'e-r1');

        final ctx = await _pumpHost(tester, container);
        container.read(librarySelectionProvider.notifier).selectAll([
          local1,
          r1,
        ]);

        final flow = excludeOrRemoveAndSay(ctx, [local1, r1], now: 5000);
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

        // Undo brings back both local and remote + playlist entry.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(await _visibleIds(db), containsAll([local1, r1, r2]));
        expect(
          (await _playlistEntries(
            db,
            pl,
          )).where((e) => e.deletedAt == null).map((e) => e.uid),
          ['e-r1'],
        );
        await expectLibraryMembershipInvariant(db);

        // Run again and let the SnackBar time out to verify commit.
        final second = excludeOrRemoveAndSay(ctx, [local1, r1], now: 6000);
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
    });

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
          now: 8000,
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
  });
}
