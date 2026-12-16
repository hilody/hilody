import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';

void main() {
  const c = SortCriterion.values;
  final expected = <BrowseList, List<SortCriterion>>{
    BrowseList.songs: [
      c[0], // title
      SortCriterion.artist,
      SortCriterion.album,
      SortCriterion.year,
      SortCriterion.dateAdded,
      SortCriterion.playCount,
      SortCriterion.duration,
    ],
    BrowseList.albums: [
      SortCriterion.title,
      SortCriterion.artist,
      SortCriterion.year,
      SortCriterion.dateAdded,
      SortCriterion.trackCount,
    ],
    BrowseList.artists: [
      SortCriterion.title,
      SortCriterion.trackCount,
      SortCriterion.albumCount,
    ],
    BrowseList.genres: [SortCriterion.title, SortCriterion.trackCount],
    BrowseList.languages: [SortCriterion.trackCount, SortCriterion.title],
    BrowseList.folders: [SortCriterion.title, SortCriterion.trackCount],
    BrowseList.albumTracks: [
      SortCriterion.trackNumber,
      SortCriterion.title,
      SortCriterion.duration,
      SortCriterion.playCount,
    ],
    BrowseList.detailSongs: [
      SortCriterion.playCount,
      SortCriterion.title,
      SortCriterion.artist,
      SortCriterion.album,
      SortCriterion.year,
      SortCriterion.duration,
    ],
    BrowseList.playlists: [SortCriterion.dateModified, SortCriterion.name],
    BrowseList.playlistTracks: [
      SortCriterion.playlistOrder,
      SortCriterion.title,
      SortCriterion.artist,
      SortCriterion.album,
      SortCriterion.duration,
      SortCriterion.playCount,
    ],
  };

  test('criteria per list match the mockup, first is default', () {
    expect(expected.keys.toSet(), BrowseList.values.toSet());
    for (final e in expected.entries) {
      expect(criteriaOf(e.key), e.value, reason: e.key.name);
      expect(defaultSortOf(e.key).primary.criterion, e.value.first);
    }
  });

  test('detail songs, languages and playlists default to descending', () {
    for (final l in BrowseList.values) {
      expect(
        defaultSortOf(l).primary.descending,
        l == BrowseList.detailSongs ||
            l == BrowseList.languages ||
            l == BrowseList.playlists,
        reason: l.name,
      );
    }
    expect(
      defaultSortOf(BrowseList.detailSongs),
      SortOrder.by(SortCriterion.playCount, descending: true),
    );
  });

  test('kind of each criterion', () {
    const text = {
      SortCriterion.title,
      SortCriterion.artist,
      SortCriterion.album,
      SortCriterion.name,
    };
    const date = {
      SortCriterion.year,
      SortCriterion.dateAdded,
      SortCriterion.dateModified,
    };
    for (final c in SortCriterion.values) {
      expect(
        c.kind,
        text.contains(c)
            ? SortKind.text
            : date.contains(c)
            ? SortKind.date
            : c == SortCriterion.playlistOrder
            ? SortKind.position
            : SortKind.number,
        reason: c.name,
      );
    }
  });

  test('SortSpec equality', () {
    const a = SortSpec(SortCriterion.year, descending: true);
    expect(a, const SortSpec(SortCriterion.year, descending: true));
    expect(
      a.hashCode,
      const SortSpec(SortCriterion.year, descending: true).hashCode,
    );
    expect(a == const SortSpec(SortCriterion.year), isFalse);
    expect(
      a.withDirection(descending: false),
      const SortSpec(SortCriterion.year),
    );
  });
}
