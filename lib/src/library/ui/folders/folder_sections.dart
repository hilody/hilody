import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/browse/list_sections.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/natural_compare.dart';
import '../../domain/browse/section_keys.dart';
import '../../domain/browse/sort_order.dart';
import '../../state/browse/section_providers.dart';
import 'folder_place.dart';

/// Groups of the flat folder rows, computed once per place, sort and filter
/// next to [flatRowsProvider] (never in a build). None for another place.
final flatSectionsProvider = Provider.autoDispose
    .family<ListSections, FlatRowsKey>((ref, key) {
      final rows = ref.watch(flatRowsProvider(key));
      return rows == null
          ? ListSections.none
          : sectionsOfFlatFolders(rows, key.sort);
    });

/// The sub-folder rows of a level with their groups.
typedef LevelRows = ({List<FolderRowItem> rows, ListSections sections});

/// Key of [levelRowsProvider].
typedef LevelRowsKey = ({FolderPlaceKey place, SortOrder sort, String filter});

/// The rows of a folder level, filtered and ordered once per place, sort and
/// filter, with their groups. Null when the place is not a level.
final levelRowsProvider = Provider.autoDispose.family<LevelRows?, LevelRowsKey>(
  (ref, key) {
    final place = ref.watch(folderPlaceProvider(key.place)).value;
    if (place is! LevelPlace) return null;
    final rows = levelRows(
      place.node,
      compact: key.place.compact,
      sort: key.sort,
      filter: key.filter,
    );
    return (rows: rows, sections: sectionsOfLevelRows(rows, key.sort));
  },
);

/// Groups of the rows of a level, already ordered by [sort]: by the name the
/// row shows (a merged chain by its first folder), or by the songs below.
ListSections sectionsOfLevelRows(List<FolderRowItem> rows, SortOrder sort) =>
    switch (sort.primary.criterion) {
      SortCriterion.title => ListSections.ofItems(
        rows,
        (r) => letterSectionOf(naturalKeyOf(r.label).folded),
      ),
      SortCriterion.trackCount => ListSections.ofItems(
        rows,
        (r) => songCountSectionOf(r.target.deepSongs),
      ),
      _ => ListSections.none,
    };
