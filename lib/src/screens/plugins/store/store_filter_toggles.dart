import '../../../plugins/state/store_filter.dart';
import '../common/plugin_labels.dart';

/// Reads and edits the filter values the Lọc sheet shows, one chip at a time.
extension StoreFilterToggles on StoreFilter {
  /// True when the "Tất cả" kind chip is selected (no specific kind chosen).
  bool get allKindsSelected => kinds.isEmpty;

  bool hasKind(StoreKindGroup group) => kinds.any(group.kinds.contains);

  bool hasState(StoreStateChip chip) => states.contains(chip);

  /// Whether the filter differs from the default one: the badge dot and the
  /// Reset button.
  bool get differsFromDefault =>
      kinds.isNotEmpty ||
      states.isNotEmpty ||
      languages.isNotEmpty ||
      authors.isNotEmpty ||
      repoIds.isNotEmpty;

  /// Selects "Tất cả", clearing any individual kind selections.
  StoreFilter selectAllKinds() =>
      kinds.isEmpty ? this : copyWith(kinds: const {});

  StoreFilter toggleKind(StoreKindGroup group) => copyWith(
    kinds: hasKind(group)
        ? ({...kinds}..removeAll(group.kinds))
        : {...kinds, ...group.kinds},
  );

  StoreFilter toggleState(StoreStateChip chip) =>
      copyWith(states: _flip(states, chip));

  StoreFilter toggleLanguage(String key) =>
      copyWith(languages: _flip(languages, key));

  StoreFilter toggleAuthor(String author) =>
      copyWith(authors: _flip(authors, author));

  StoreFilter toggleRepo(int id) => copyWith(repoIds: _flip(repoIds, id));

  /// Every value cleared; the search text stays.
  StoreFilter get withoutValues => StoreFilter(query: query);
}

Set<T> _flip<T>(Set<T> set, T value) =>
    set.contains(value) ? ({...set}..remove(value)) : {...set, value};
