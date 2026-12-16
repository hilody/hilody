import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/browse/menu_targets.dart';
import 'package:hilody/src/library/domain/info/song_details.dart';
import 'package:hilody/src/library/state/browse/list_prefs_providers.dart';
import 'package:hilody/src/library/ui/detail/see_all_page.dart';
import 'package:hilody/src/library/ui/info/song_info_spec.dart';
import 'package:hilody/src/library/ui/info/song_info_tag_rows.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

void main() {
  testWidgets(
    'artist page shows 3 shelves, hides empty shelves, opens singles see-all',
    (tester) async {
      final h = await pumpLibrary(tester, initial: '/library/songs');
      final lpId = await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 'mia/lp.flac',
        title: 'LP Song',
        artists: ['Mia'],
        album: 'My LP',
        albumArtist: 'Mia',
        year: 2020,
      );
      final singleId = await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 'mia/single.flac',
        title: 'Hit Song',
        artists: ['Mia'],
        album: 'Hit Single',
        albumArtist: 'Mia',
        year: 2021,
      );
      final epId = await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 'mia/ep.flac',
        title: 'EP Song',
        artists: ['Mia'],
        album: 'Mini EP',
        albumArtist: 'Mia',
        year: 2018,
      );
      await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 'va/1.flac',
        title: 'VA Song',
        artists: ['Mia'],
        album: 'Summer Hits',
        albumArtist: 'Various Artists',
        year: 2022,
      );
      // Artist with only one own album (no singles, no appears-on).
      await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 'solo/1.flac',
        title: 'Solo Song',
        artists: ['Solo'],
        album: 'Only LP',
        albumArtist: 'Solo',
        year: 2019,
      );
      await h.db.customStatement(
        "UPDATE tracks SET release_type = 'album' WHERE id = $lpId",
      );
      await h.db.customStatement(
        "UPDATE tracks SET release_type = 'single' WHERE id = $singleId",
      );
      await h.db.customStatement(
        "UPDATE tracks SET release_type = 'ep' WHERE id = $epId",
      );
      await h.settle(tester);

      // Mia has all 3 shelves.
      h.router.go(LibraryLocations.artist(ArtistKey('mia')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle(tester, rounds: 3);

      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('Singles & EPs'), findsOneWidget);
      expect(find.text('Appears on'), findsOneWidget);
      expect(find.text('Single · 2021'), findsOneWidget);
      expect(find.text('EP · 2018'), findsOneWidget);
      expect(find.text('Various Artists · 2022'), findsOneWidget);

      // Singles & EPs see-all route works.
      h.router.go(SeeAllLocations.artistSingles(ArtistKey('mia')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle(tester, rounds: 3);
      expect(find.text('Singles & EPs · Mia'), findsOneWidget);
      expect(find.text('Hit Single'), findsOneWidget);
      expect(find.text('Mini EP'), findsOneWidget);
      expect(find.text('Not found'), findsNothing);

      // Solo has only Albums shelf; empty shelves are hidden.
      h.router.go(LibraryLocations.artist(ArtistKey('solo')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle(tester, rounds: 3);
      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('Singles & EPs'), findsNothing);
      expect(find.text('Appears on'), findsNothing);

      await unmountApp(tester);
    },
  );

  testWidgets(
    'artists tab switches role, persists setting, and opens composer page',
    (tester) async {
      final h = await pumpLibrary(tester, initial: '/library/artists');
      final id = await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: '1.flac',
        title: 'Symphony',
        artists: ['Performer'],
        album: 'Works',
        albumArtist: 'Owner',
        year: 2020,
      );
      await h.db.customStatement(
        'INSERT INTO track_composers (track_id, composer_key, composer_name, position) '
        "VALUES ($id, 'bach', 'Bach', 0)",
      );
      await h.settle(tester);

      // Default role: Artists -> Performer.
      expect(find.text('Performer'), findsOneWidget);
      expect(find.text('Bach'), findsNothing);

      // Open role dropdown and pick Composers.
      await tester.tap(find.byType(ListSortChip).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Composers'));
      await tester.pumpAndSettle();
      await h.settle(tester, rounds: 3);

      expect(h.container.read(artistTabRoleProvider), ArtistRole.composer);
      expect(find.text('Bach'), findsOneWidget);
      expect(find.text('Composer'), findsOneWidget);

      // Tap Bach -> opens composer detail page (not Not found).
      await tester.tap(find.text('Bach'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle(tester, rounds: 3);

      expect(h.location, LibraryLocations.composer(ArtistKey('bach')));
      expect(find.text('Not found'), findsNothing);
      expect(find.text('Composer'), findsOneWidget);
      expect(find.text('Symphony'), findsOneWidget);
      expect(find.text('Albums'), findsNothing);

      await unmountApp(tester);
    },
  );

  testWidgets(
    'album page renders multi-owner links and plain Various Artists for VA',
    (tester) async {
      final h = await pumpLibrary(tester, initial: '/library/songs');
      await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 'duet/1.flac',
        title: 'Track 1',
        artists: ['Bruno Mars', 'Anderson .Paak'],
        album: 'Silk Sonic',
        albumArtist: 'Bruno Mars; Anderson .Paak',
        year: 2021,
      );
      await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 'va/1.flac',
        title: 'Comp Track',
        artists: ['Mia'],
        album: 'Now 99',
        albumArtist: 'Various Artists',
        year: 2023,
      );
      await h.settle(tester);

      // Multi-owner album: 2 KTextLinks.
      final duetKey = AlbumKey('bruno mars; anderson .paak', 'silk sonic');
      h.router.go(LibraryLocations.album(duetKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle(tester, rounds: 3);

      final links = tester.widgetList<KTextLink>(find.byType(KTextLink));
      expect(links.map((l) => l.text), ['Bruno Mars', 'Anderson .Paak']);

      // Tap second link -> opens Anderson .Paak's artist page.
      await tester.tap(find.text('Anderson .Paak'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle(tester, rounds: 3);
      expect(h.location, LibraryLocations.artist(ArtistKey('anderson .paak')));

      // VA album: plain text "Various Artists", no KTextLink.
      final vaKey = albumKeyFor(
        album: 'Now 99',
        albumArtist: 'Various Artists',
        artists: ['Mia'],
      )!;
      h.router.go(LibraryLocations.album(vaKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle(tester, rounds: 3);

      expect(find.text('Various Artists'), findsOneWidget);
      expect(find.byType(KTextLink), findsNothing);

      await unmountApp(tester);
    },
  );

  test('song info tagRows builds multi-links for album artists, genres, composers and plain VA', () {
    final l10n = AppLocalizationsEn();
    final multi = SongDetails(
      id: const TrackId(1),
      title: 'Leave the Door Open',
      status: SongFileStatus.present,
      addedAt: 0,
      folder: null,
      albumArtists: [
        ArtistRef(ArtistKey('bruno mars'), 'Bruno Mars'),
        ArtistRef(ArtistKey('anderson .paak'), 'Anderson .Paak'),
      ],
      genres: const [GenreRef('r&b', 'R&B'), GenreRef('soul', 'Soul')],
      composers: [
        ArtistRef(ArtistKey('bruno mars'), 'Bruno Mars'),
        ArtistRef(ArtistKey('brandon anderson'), 'Brandon Anderson'),
      ],
    );
    final rows = {
      for (final r in tagRows(l10n, multi, DateTime(2026))) r.id: r,
    };
    expect(rows[InfoRowId.albumArtist]!.links.map((l) => l.location), [
      LibraryLocations.artist(ArtistKey('bruno mars')),
      LibraryLocations.artist(ArtistKey('anderson .paak')),
    ]);
    expect(rows[InfoRowId.genre]!.links.map((l) => l.location), [
      LibraryLocations.genre('r&b'),
      LibraryLocations.genre('soul'),
    ]);
    expect(rows[InfoRowId.composer]!.links.map((l) => l.location), [
      LibraryLocations.composer(ArtistKey('bruno mars')),
      LibraryLocations.composer(ArtistKey('brandon anderson')),
    ]);

    final va = SongDetails(
      id: const TrackId(2),
      title: 'Comp Song',
      status: SongFileStatus.present,
      addedAt: 0,
      folder: null,
      isVa: true,
    );
    final vaRows = {for (final r in tagRows(l10n, va, DateTime(2026))) r.id: r};
    expect(vaRows[InfoRowId.albumArtist]!.kind, InfoRowKind.text);
    expect(vaRows[InfoRowId.albumArtist]!.value, 'Various Artists');
    expect(vaRows[InfoRowId.albumArtist]!.links, isEmpty);
  });
}
