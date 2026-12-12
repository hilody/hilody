import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/album_artist_queries.dart';
import 'package:kanaru/src/library/data/browse/detail_queries.dart';
import 'package:kanaru/src/library/data/browse/folder_rows_query.dart';
import 'package:kanaru/src/library/data/browse/genre_language_queries.dart';
import 'package:kanaru/src/library/data/browse/menu_queries.dart';
import 'package:kanaru/src/library/data/home/home_repository.dart';
import 'package:kanaru/src/library/data/library_overview_query.dart';
import 'package:kanaru/src/library/data/scan/library_counts.dart';
import 'package:kanaru/src/library/data/search/track_lookup_query.dart';
import 'package:kanaru/src/library/data/search/track_search_query.dart';
import 'package:kanaru/src/library/domain/browse/browse_items.dart';
import 'package:kanaru/src/library/domain/home/home_limits.dart';
import 'package:kanaru/src/library/domain/home/home_windows.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import 'bench_case.dart';
import 'library_scale_fixture.dart';

/// Albums, artists, detail pages, genres, folders, menus, counts, lookup and
/// search: every read of the visible-track predicate except the song lists.
List<BenchCase> browseCases(AppDatabase db, CasePicks p) {
  final s = p.scopes;
  return [
    // Album tab, artist page, genre albums.
    BenchCase(
      'albumSummaries.all',
      () async => (await albumSummaries(db)).length,
    ),
    BenchCase(
      'albumSummaries.newestFirst',
      () async => (await albumSummaries(db, newestFirst: true)).length,
    ),
    for (final name in ['genre', 'artist.big', 'language.en', 'folder.deep'])
      BenchCase(
        'albumSummaries.scope.$name',
        () async => (await albumSummaries(db, scope: s[name]!)).length,
      ),
    BenchCase(
      'albumSummaries.ownedBy.big',
      () async => (await albumSummaries(db, ownedBy: p.bigOwner.key)).length,
    ),
    BenchCase(
      'albumSummaries.ownedBy.small',
      () async => (await albumSummaries(db, ownedBy: p.smallOwner.key)).length,
    ),
    BenchCase(
      'albumSummaries.notOwnedBy.big',
      () async => (await albumSummaries(db, notOwnedBy: p.bigOwner.key)).length,
    ),
    BenchCase(
      'albumSummaries.featuring.big',
      () async => (await albumSummaries(
        db,
        featuring: p.bigArtist.key,
        notOwnedBy: p.bigArtist.key,
        newestFirst: true,
      )).length,
    ),
    BenchCase(
      'albumSummaries.featuring.small',
      () async => (await albumSummaries(
        db,
        featuring: p.smallArtist.key,
        notOwnedBy: p.smallArtist.key,
        newestFirst: true,
      )).length,
    ),
    BenchCase(
      'albumSummariesFor.50',
      () async => (await albumSummariesFor(db, p.albumKeys)).length,
    ),
    BenchCase(
      'albumSummariesFor.1',
      () async => (await albumSummariesFor(db, [p.albumKeys.first])).length,
    ),
    // Artists tab and artist cards.
    for (final role in ArtistRole.values)
      BenchCase(
        'artistSummaries.${role.name}',
        () async => (await artistSummaries(db, role: role)).length,
      ),
    for (final name in ['genre', 'albumArtist.big', 'folder.deep'])
      BenchCase(
        'artistSummaries.scope.$name',
        () async => (await artistSummaries(db, scope: s[name]!)).length,
      ),
    BenchCase(
      'artistSummariesFor.50',
      () async => (await artistSummariesFor(db, p.artistKeys)).length,
    ),
    BenchCase(
      'artistCardsFor.20',
      () async =>
          (await artistCardsFor(db, p.artistKeys.take(20).toList())).length,
    ),
    BenchCase(
      'artistCardsFor.big',
      () async => (await artistCardsFor(db, [p.bigArtist.encode()])).length,
    ),
    // Detail pages.
    BenchCase(
      'artistAlbums.bigOwner',
      () async => (await artistAlbums(db, p.bigOwner)).own.length,
    ),
    BenchCase(
      'artistAlbums.smallOwner',
      () async => (await artistAlbums(db, p.smallOwner)).own.length,
    ),
    BenchCase(
      'artistAlbums.bigArtist',
      () async => (await artistAlbums(db, p.bigArtist)).appears.length,
    ),
    BenchCase(
      'albumOwnerKey.big',
      () async => await albumOwnerKey(db, p.bigAlbum) == null ? 0 : 1,
    ),
    BenchCase(
      'albumOwnerKey.small',
      () async => await albumOwnerKey(db, p.smallAlbum) == null ? 0 : 1,
    ),
    BenchCase(
      'albumArtistName.big',
      () async => await albumArtistName(db, p.bigOwner) == null ? 0 : 1,
    ),
    BenchCase(
      'albumArtistName.small',
      () async => await albumArtistName(db, p.smallOwner) == null ? 0 : 1,
    ),
    for (final name in ['genre', 'composer', 'language.en'])
      BenchCase(
        'groupShelves.$name',
        () async => (await groupShelves(db, s[name]!)).artists.length,
      ),
    for (final e in s.entries)
      BenchCase(
        'groupTotals.${e.key}',
        () async => (await groupTotals(db, e.value)).tracks,
      ),
    BenchCase('genreSummaries', () async => (await genreSummaries(db)).length),
    BenchCase(
      'languageSummaries',
      () async => (await languageSummaries(db)).length,
    ),
    // Folders and menus.
    BenchCase(
      'folderRows.local',
      () async => (await folderRows(db, [p.localSourceId])).length,
    ),
    BenchCase(
      'folderRows.allSources',
      () async => (await folderRows(db, [
        p.localSourceId,
        ...p.pluginSourceIds,
      ])).length,
    ),
    for (final name in [
      'all',
      'genre',
      'artist.big',
      'album.small',
      'albumArtist.big',
      'language.en',
    ])
      BenchCase(
        'foldersOf.$name',
        () async => (await foldersOf(db, s[name]!)).length,
      ),
    BenchCase(
      'trackLinks.local',
      () async => await trackLinks(db, TrackId(p.localTrackId)) == null ? 0 : 1,
    ),
    BenchCase(
      'trackLinks.remote',
      () async =>
          await trackLinks(db, TrackId(p.remoteTrackId)) == null ? 0 : 1,
    ),
    ..._homeCases(db),
    BenchCase(
      'countsForFinished',
      () async => (await countsForFinished(db)).tracks,
    ),
    BenchCase(
      'libraryOverview',
      () async => (await LibraryOverviewQuery(db).read()).songs,
    ),
    BenchCase(
      'trackLookup.visibleOf',
      () async =>
          (await TrackLookupQuery(db).visibleOf(p.lookupIds)).visible.length,
    ),
    BenchCase(
      'trackSearch.common',
      () async => (await TrackSearchQuery(db).searchTracks('love')).total,
    ),
    BenchCase(
      'trackSearch.commonPage',
      () async => (await TrackSearchQuery(
        db,
      ).searchTracks('love', offset: 100, limit: 50)).rows.length,
    ),
    BenchCase(
      'trackSearch.rare',
      () async => (await TrackSearchQuery(db).searchTracks(p.rareToken)).total,
    ),
  ];
}

/// The Home shelves, through the repository the Home page uses. The album
/// and artist cards run the key read and the summary read in one call.
List<BenchCase> _homeCases(AppDatabase db) {
  final repo = HomeRepository(db);
  final memories = memoriesWindow(benchNow);
  final since = addedWindowSince(HomeAddedWindow.day30, benchNow);
  final dayStart = benchNow.subtract(const Duration(days: 30));
  return [
    BenchCase(
      'home.recent',
      () async => (await repo.recentTrackIds(homeShelfLimit)).length,
    ),
    BenchCase(
      'home.memories',
      () async => (await repo.memoryTrackIds(
        memories.start,
        memories.end,
        homeShelfLimit,
      )).length,
    ),
    BenchCase(
      'home.added',
      () async => (await repo.addedTrackIds(
        since: since,
        limit: homeShelfLimit,
      )).length,
    ),
    BenchCase(
      'home.addedSeeAll',
      () async => (await repo.addedTrackIds(limit: homeSeeAllCap)).length,
    ),
    BenchCase(
      'home.addedBounds',
      () async => await repo.addedBounds() == null ? 0 : 1,
    ),
    BenchCase(
      'home.addedDays',
      () async => (await repo.addedDays(
        dayStart.millisecondsSinceEpoch,
        benchNow.millisecondsSinceEpoch,
      )).length,
    ),
    BenchCase('home.hasTracks', () async => await repo.hasTracks() ? 1 : 0),
    BenchCase('home.albums', () async {
      final keys = await repo.recentAlbumKeys(homeShelfLimit);
      return (await repo.albumSummaries(keys)).length;
    }),
    BenchCase('home.artists', () async {
      final keys = await repo.recentArtistKeys(homeShelfLimit);
      return (await repo.artistSummaries(keys)).length;
    }),
  ];
}
