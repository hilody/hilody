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
import 'package:hilody/src/library/ui/membership/exclude_flow.dart';
import 'package:hilody/src/library/ui/menus/menu_loaders.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';
import '../../browse/support/library_fixture.dart';
import '../menus/menu_fixtures.dart';

class _ThrowingMembership implements LibraryMembership {
  _ThrowingMembership({this.failExclude = false, this.failUndo = false});

  final bool failExclude;
  final bool failUndo;
  int undoCalls = 0;

  @override
  Future<Exclusion> exclude(Iterable<TrackId> ids, int now) async {
    if (failExclude) throw StateError('exclude boom');
    return Exclusion(ids, now);
  }

  @override
  Future<void> undoExclusion(Exclusion receipt) async {
    undoCalls++;
    if (failUndo) throw StateError('undo boom');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<BuildContext> _pumpHost(
  WidgetTester tester,
  ProviderContainer container,
) async {
  late BuildContext captured;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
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

void main() {
  group('menu loaders: local-only vs remote scopes', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int localSrc;
    late int remoteSrc;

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
      remoteSrc = await addSource(db, name: 'Online');
    });

    test(
      'album, artist, and selection menus enable hide for local-only scopes '
      'and switch to the mixed hide row when a remote song is present',
      () async {
        final localId = TrackId(
          await addLibraryTrack(
            db,
            source: localSrc,
            locator: 'a.flac',
            title: 'Local Track',
            artists: ['Miles'],
            album: 'Blue',
            albumArtist: 'Miles',
          ),
        );
        final albumKey = albumKeyOf('Blue', 'Miles');
        final artistKey = ArtistKey(groupKey('Miles'));

        // Local-only album & artist.
        final localAlbum = await albumMenuSpec(
          container,
          env(),
          albumKey,
          const MenuOrigin.list(),
        );
        expect(rowOf(localAlbum, MenuItemId.hide).soon, isFalse);
        expect(rowOf(localAlbum, MenuItemId.hide).active, isTrue);

        final localArtist = await artistMenuSpec(
          container,
          env(),
          artistKey,
          const MenuOrigin.list(),
        );
        expect(rowOf(localArtist, MenuItemId.hide).soon, isFalse);
        expect(rowOf(localArtist, MenuItemId.hide).active, isTrue);

        // Local-only selection.
        container.read(librarySelectionProvider.notifier).selectAll([localId]);
        final localSelection = await selectionMenuSpec(container, env());
        expect(rowOf(localSelection, MenuItemId.hide).soon, isFalse);
        expect(rowOf(localSelection, MenuItemId.hide).active, isTrue);

        // Add a remote track to the same album & artist and into the library.
        final remoteId = TrackId(
          await addLibraryTrack(
            db,
            source: remoteSrc,
            locator: 'r-1',
            title: 'Remote Track',
            artists: ['Miles'],
            album: 'Blue',
            albumArtist: 'Miles',
            status: TrackStatus.remote,
          ),
        );
        await container.read(libraryMembershipProvider).addRemote([
          remoteId,
        ], 2000);

        const expectedMixed =
            '1 local song: keep files · 1 online song: remove';

        final mixedAlbum = await albumMenuSpec(
          container,
          env(),
          albumKey,
          const MenuOrigin.list(),
        );
        expect(rowOf(mixedAlbum, MenuItemId.hide).soon, isFalse);
        expect(rowOf(mixedAlbum, MenuItemId.hide).active, isTrue);
        expect(rowOf(mixedAlbum, MenuItemId.hide).subtitle, expectedMixed);
        expect(rowOf(mixedAlbum, MenuItemId.delete).subtitle, '1 file');

        final mixedArtist = await artistMenuSpec(
          container,
          env(),
          artistKey,
          const MenuOrigin.list(),
        );
        expect(rowOf(mixedArtist, MenuItemId.hide).soon, isFalse);
        expect(rowOf(mixedArtist, MenuItemId.hide).active, isTrue);
        expect(rowOf(mixedArtist, MenuItemId.hide).subtitle, expectedMixed);
        expect(rowOf(mixedArtist, MenuItemId.delete).subtitle, '1 file');

        container.read(librarySelectionProvider.notifier).selectAll([
          localId,
          remoteId,
        ]);
        final mixedSelection = await selectionMenuSpec(container, env());
        expect(rowOf(mixedSelection, MenuItemId.hide).soon, isFalse);
        expect(rowOf(mixedSelection, MenuItemId.hide).active, isTrue);
        expect(rowOf(mixedSelection, MenuItemId.hide).subtitle, expectedMixed);
        expect(rowOf(mixedSelection, MenuItemId.delete).subtitle, '1 file');
      },
    );
  });

  group('excludeAndSay with real database', () {
    late AppDatabase db;
    late ProviderContainer container;
    late TrackId first;
    late TrackId second;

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
      final src = await addSource(db);
      first = TrackId(
        await addLibraryTrack(
          db,
          source: src,
          locator: '1.flac',
          title: 'So What',
          artists: ['Miles'],
        ),
      );
      second = TrackId(
        await addLibraryTrack(
          db,
          source: src,
          locator: '2.flac',
          title: 'Blue in Green',
          artists: ['Miles'],
        ),
      );
    });

    testWidgets(
      'excludes song from library and selection, shows SnackBar, and Undo '
      'brings it back',
      (tester) async {
        final ctx = await _pumpHost(tester, container);
        container.read(librarySelectionProvider.notifier).selectAll([
          first,
          second,
        ]);

        await excludeAndSay(ctx, [first], singleTitle: 'So What', now: 5000);
        await tester.pumpAndSettle();

        expect(await _visibleIds(db), [second]);
        expect(container.read(librarySelectionProvider).ids, [second]);
        expect(find.text('Removed “So What” from the library'), findsOneWidget);
        expect(find.text('Undo'), findsOneWidget);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(await _visibleIds(db), [second, first]);
      },
    );

    testWidgets('excludes multiple songs and shows count SnackBar', (
      tester,
    ) async {
      final ctx = await _pumpHost(tester, container);
      container.read(librarySelectionProvider.notifier).selectAll([
        first,
        second,
      ]);

      await excludeAndSay(ctx, [first, second], now: 6000);
      await tester.pumpAndSettle();

      expect(await _visibleIds(db), isEmpty);
      expect(container.read(librarySelectionProvider).ids, isEmpty);
      expect(find.text('Removed 2 songs from the library'), findsOneWidget);
    });

    test('an excluded favourite song stays in Favorites', () async {
      await container.read(favoritesControllerProvider).setFavorite([
        first,
      ], true);
      final hold = container.listen(favoriteTrackIdsProvider, (_, _) {});
      addTearDown(hold.close);
      expect(
        await container.read(favoriteTrackIdsProvider.future),
        contains(first),
      );

      await container.read(libraryMembershipProvider).exclude([first], 7000);
      expect(await _visibleIds(db), isNot(contains(first)));

      // Favorites still contains the excluded track.
      await Future<void>.delayed(Duration.zero);
      expect(container.read(favoriteTrackIdsProvider).value, contains(first));
    });
  });

  group('excludeAndSay errors', () {
    testWidgets('shows error SnackBar when exclude throws', (tester) async {
      final container = ProviderContainer(
        overrides: [
          libraryMembershipProvider.overrideWithValue(
            _ThrowingMembership(failExclude: true),
          ),
        ],
      );
      addTearDown(container.dispose);
      final ctx = await _pumpHost(tester, container);
      container.read(librarySelectionProvider.notifier).selectAll([
        const TrackId(1),
      ]);

      await excludeAndSay(ctx, const [TrackId(1)], singleTitle: 'So What');
      await tester.pumpAndSettle();

      expect(find.text('Could not remove from the library'), findsOneWidget);
      // Selection stays untouched when exclude failed.
      expect(container.read(librarySelectionProvider).ids, [const TrackId(1)]);
    });

    testWidgets('shows error SnackBar when undo throws', (tester) async {
      final fake = _ThrowingMembership(failUndo: true);
      final container = ProviderContainer(
        overrides: [libraryMembershipProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      final ctx = await _pumpHost(tester, container);

      await excludeAndSay(
        ctx,
        const [TrackId(1)],
        singleTitle: 'So What',
        now: 8000,
      );
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(fake.undoCalls, 1);
      expect(find.text('Could not undo'), findsOneWidget);
    });
  });
}
