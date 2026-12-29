import '../../domain/results/chip_cards.dart';
import '../../domain/results/result_kind.dart';
import '../../state/search/online_search_state.dart';
import '../states/first_page_states.dart' show showsResultsHeading;

/// A chosen chip: one [ResultKind], or one of the source's own filters by its
/// input. Null stands for "Tất cả".
typedef ResultChip = ({ResultKind? kind, String? input});

/// The chips after "Tất cả": the kinds the source has cards or a filter for,
/// then its filters that stand for no kind.
List<ResultChip> resultChips(SearchResults results) => [
  for (final kind in ResultKind.values)
    if (results.kindFilters.containsKey(kind) ||
        chipCards(kind, results.sections).isNotEmpty)
      (kind: kind, input: null),
  for (final f in results.filters)
    if (!results.kindFilters.containsValue(f.input))
      (kind: null, input: f.input),
];

/// The plugin filter [chip] asks with; null = it lives on the unfiltered
/// answer alone.
String? chipFilter(ResultChip? chip, OnlineSearchView unfiltered) {
  final kind = chip?.kind;
  if (kind == null) return chip?.input;
  return unfiltered is SearchResults ? unfiltered.kindFilters[kind] : null;
}

/// Whether the page draws its "Kết quả cho" heading: a kind chip with cards
/// already seen keeps it whatever its own search does. [view] is the answer of
/// [chipFilter].
bool showsChipHeading(
  ResultChip? chip,
  OnlineSearchView unfiltered,
  OnlineSearchView view,
) {
  final kind = chip?.kind;
  if (kind != null &&
      unfiltered is SearchResults &&
      chipCards(kind, unfiltered.sections).isNotEmpty) {
    return true;
  }
  return showsResultsHeading(view, chipChosen: chip != null);
}
