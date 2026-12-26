import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/domain/membership/library_membership.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../library/browse/support/library_fixture.dart';
import 'library_host.dart';

class _ThrowingRestoreMembership implements LibraryMembership {
  _ThrowingRestoreMembership(this._songs);

  final List<ExcludedSong> _songs;

  @override
  Stream<List<ExcludedSong>> watchExcluded() => Stream.value(_songs);

  @override
  Stream<int> watchExcludedCount() => Stream.value(_songs.length);

  @override
  Future<int> restore(Iterable<TrackId> ids) =>
      Future.error(StateError('restore boom'));

  @override
  Future<int> restoreAll() => Future.error(StateError('restoreAll boom'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<List<TrackId>> _visibleIds(AppDatabase db) =>
    songIds(db, const SongScope.all(), SortOrder.by(SortCriterion.title), '');

void main() {
  testWidgets('empty state shows KEmpty with expected message', (tester) async {
    await openLibrary(tester, location: SettingsPaths.removed);
    expect(find.byType(KEmpty), findsOneWidget);
    expect(
      find.text(
        'No removed songs. Remove a song from the ⋮ menu › Remove from library.',
      ),
      findsOneWidget,
    );
    expect(find.text('Restore all'), findsNothing);
  });

  testWidgets(
    'lists excluded songs with titled Restore semantics, and Restore brings '
    'a song back to the library',
    (tester) async {
      final h = await openLibrary(tester, location: SettingsPaths.removed);
      final src = await addSource(h.db);
      final id1 = TrackId(
        await addLibraryTrack(
          h.db,
          source: src,
          locator: '1.flac',
          title: 'Yellow',
          artists: ['Coldplay'],
          album: 'Parachutes',
        ),
      );
      final id2 = TrackId(
        await addLibraryTrack(
          h.db,
          source: src,
          locator: '2.flac',
          title: 'Fix You',
          artists: ['Coldplay'],
          album: 'X&Y',
        ),
      );
      final membership = h.settings.container.read(libraryMembershipProvider);
      await membership.exclude([id1], 1000);
      await membership.exclude([id2], 2000);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'These songs do not appear in the library, even after a rescan. '
          'The files stay on your device.',
        ),
        findsOneWidget,
      );
      expect(find.text('Yellow'), findsOneWidget);
      expect(find.text('Fix You'), findsOneWidget);
      expect(find.text('Restore all'), findsOneWidget);
      expect(find.text('2 songs back to the library'), findsOneWidget);
      // Covers and names come from one batch read, not a stream per row.
      for (final id in [id1, id2]) {
        // ignore: deprecated_member_use -- riverpod 3.5 has no `.exist` yet
        expect(h.settings.container.exists(trackInfoProvider(id)), isFalse);
      }

      // Semantics label on each Restore button includes the song title.
      final restoreYellow = find.bySemanticsLabel('Restore “Yellow”');
      expect(restoreYellow, findsOneWidget);
      expect(find.bySemanticsLabel('Restore “Fix You”'), findsOneWidget);

      // Restore through the accessibility action, as a screen reader does.
      tester.semantics.tap(find.semantics.byLabel('Restore “Yellow”'));
      await tester.pumpAndSettle();

      expect(find.text('“Yellow” is back in the library'), findsOneWidget);
      expect(find.text('Yellow'), findsNothing);
      expect(find.text('Fix You'), findsOneWidget);
      expect(await _visibleIds(h.db), [id1]);
    },
  );

  testWidgets(
    'Restore all restores every excluded song and transitions to empty state',
    (tester) async {
      final h = await openLibrary(tester, location: SettingsPaths.removed);
      final src = await addSource(h.db);
      final id1 = TrackId(
        await addLibraryTrack(
          h.db,
          source: src,
          locator: '1.flac',
          title: 'Alpha',
          artists: ['Artist'],
        ),
      );
      final id2 = TrackId(
        await addLibraryTrack(
          h.db,
          source: src,
          locator: '2.flac',
          title: 'Beta',
          artists: ['Artist'],
        ),
      );
      await h.settings.container.read(libraryMembershipProvider).exclude([
        id1,
        id2,
      ], 3000);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Restore all'));
      await tester.pumpAndSettle();

      expect(find.text('Restored all songs'), findsOneWidget);
      expect(find.byType(KEmpty), findsOneWidget);
      expect(await _visibleIds(h.db), [id1, id2]);
    },
  );

  testWidgets('shows error SnackBar when restore or restoreAll throws', (
    tester,
  ) async {
    const song = (
      id: TrackId(99),
      title: 'Broken',
      artist: 'Someone',
      album: 'Album',
      excludedAt: 1000,
    );
    await openLibrary(
      tester,
      location: SettingsPaths.removed,
      overrides: [
        libraryMembershipProvider.overrideWithValue(
          _ThrowingRestoreMembership([song]),
        ),
      ],
    );

    await tester.tap(find.bySemanticsLabel('Restore “Broken”'));
    await tester.pumpAndSettle();
    expect(find.text('Could not restore'), findsOneWidget);
    // Clear the first toast so the next assert proves Restore all has its own.
    ScaffoldMessenger.of(tester.element(find.text('Restore all')))
        .clearSnackBars();
    await tester.pumpAndSettle();
    expect(find.text('Could not restore'), findsNothing);

    await tester.tap(find.text('Restore all'));
    await tester.pumpAndSettle();
    expect(find.text('Could not restore'), findsOneWidget);
  });
}
