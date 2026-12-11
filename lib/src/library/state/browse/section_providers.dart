import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/browse/browse_items.dart';
import '../../domain/browse/folder_tree.dart';
import '../../domain/browse/list_sections.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/natural_compare.dart';
import '../../domain/browse/section_keys.dart';
import '../../domain/browse/sort_order.dart';
import '../../domain/playlists/playlist_models.dart';
import 'collection_providers.dart';

// Groups of the lists held in memory. Each is one pass over the list that is
// already sorted, and takes its key from the string the sort compared by, so
// a group never disagrees with the rows around it. The song lists' groups
// come from the database with their ids (`songListDataProvider`).

SectionKey _nameKey(String? name) =>
    name == null ? SectionKey.missing : letterSectionOf(sortKeyOf(name));

SectionKey _naturalNameKey(String? name) => name == null
    ? SectionKey.missing
    : letterSectionOf(naturalKeyOf(name).folded);

/// Groups of the sorted album list; none while it loads or for an order that
/// has no groups.
final albumSectionsProvider = Provider.autoDispose
    .family<ListSections, CollectionViewKey>((ref, key) {
      final albums = ref.watch(albumListProvider(key)).value;
      if (albums == null) return ListSections.none;
      final SectionKey Function(AlbumSummary)? keyOf =
          switch (key.sort.primary.criterion) {
            SortCriterion.title => (a) => _nameKey(a.title),
            SortCriterion.artist => (a) => _nameKey(a.artist),
            SortCriterion.year => (a) => yearSectionOf(a.year),
            SortCriterion.dateAdded => (a) => monthSectionOf(a.addedAt),
            SortCriterion.trackCount => (a) => songCountSectionOf(a.trackCount),
            _ => null,
          };
      return keyOf == null
          ? ListSections.none
          : ListSections.ofItems(albums, keyOf);
    });

/// Groups of the sorted artist list.
final artistSectionsProvider = Provider.autoDispose
    .family<ListSections, CollectionViewKey>((ref, key) {
      final artists = ref.watch(artistListProvider(key)).value;
      if (artists == null) return ListSections.none;
      final SectionKey Function(ArtistSummary)? keyOf = switch (key
          .sort
          .primary
          .criterion) {
        SortCriterion.title => (a) => _nameKey(a.name),
        SortCriterion.trackCount => (a) => songCountSectionOf(a.trackCount),
        SortCriterion.albumCount => (a) => albumCountSectionOf(a.albumCount),
        _ => null,
      };
      return keyOf == null
          ? ListSections.none
          : ListSections.ofItems(artists, keyOf);
    });

/// Groups of the sorted genre list.
final genreSectionsProvider = Provider.autoDispose
    .family<ListSections, CollectionViewKey>((ref, key) {
      final genres = ref.watch(genreListProvider(key)).value;
      if (genres == null) return ListSections.none;
      final SectionKey Function(GenreSummary)? keyOf =
          switch (key.sort.primary.criterion) {
            SortCriterion.title => (g) => _nameKey(g.name),
            SortCriterion.trackCount => (g) => songCountSectionOf(g.trackCount),
            _ => null,
          };
      return keyOf == null
          ? ListSections.none
          : ListSections.ofItems(genres, keyOf);
    });

/// Groups of the flat folder rows, already filtered and ordered by [sort].
ListSections sectionsOfFlatFolders(List<FlatFolder> rows, SortOrder sort) =>
    switch (sort.primary.criterion) {
      SortCriterion.title => ListSections.ofItems(
        rows,
        (f) => _naturalNameKey(f.name),
      ),
      SortCriterion.trackCount => ListSections.ofItems(
        rows,
        (f) => songCountSectionOf(f.songCount),
      ),
      _ => ListSections.none,
    };

/// Groups of the subfolders of one folder of the tree, in the name order the
/// tree gives them.
ListSections sectionsOfSubfolders(List<FolderNode> folders) =>
    ListSections.ofItems(folders, (f) => _naturalNameKey(f.name));

/// Groups of the playlist entries a page shows (already sorted by [sort] and
/// filtered, missing songs included). Text keys come from the entry's raw
/// text, as `sortPlaylistEntries` compares it; the playlist's own order has
/// no groups.
ListSections sectionsOfPlaylistEntries(
  List<PlaylistEntryView> shown,
  SortOrder sort,
) => switch (sort.primary.criterion) {
  SortCriterion.title => ListSections.ofItems(
    shown,
    (e) => _naturalNameKey(e.info.title),
  ),
  SortCriterion.artist => ListSections.ofItems(
    shown,
    (e) => _naturalNameKey(e.info.artist),
  ),
  SortCriterion.album => ListSections.ofItems(
    shown,
    (e) => _naturalNameKey(e.info.album),
  ),
  SortCriterion.duration => ListSections.ofItems(
    shown,
    (e) => durationSectionOf(e.info.durationMs),
  ),
  SortCriterion.playCount => ListSections.ofItems(
    shown,
    (e) => playsSectionOf(e.info.playCount),
  ),
  _ => ListSections.none,
};
