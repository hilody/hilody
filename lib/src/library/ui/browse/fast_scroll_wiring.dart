import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/library_keys.dart';
import '../../domain/browse/list_sort.dart';
import 'library_labels.dart';

/// Characters the type-ahead leaves alone: the audio shortcuts `M`, `[` and
/// `]` always win.
const typeAheadIgnored = {'m', 'M', '[', ']'};

/// Words of the jump sheet of a list sorted by [sort] with [total] rows of
/// [unit] ("songs"); [countLabel] writes the count on a group tile.
KFastScrollSheetTexts fastScrollSheetTexts(
  AppLocalizations l10n, {
  required SortCriterion sort,
  required int total,
  required String unit,
  required String Function(int count) countLabel,
}) => KFastScrollSheetTexts(
  title: l10n.libraryJumpTitle,
  subtitle: l10n.libraryJumpSubtitle(
    sortCriterionLabel(l10n, sort).toLowerCase(),
    total,
    unit,
  ),
  countLabel: countLabel,
);

/// What the typed text is compared with, for the hint ("name", "artist"): the
/// first criterion's name. A song list sorted by a number or a date compares
/// the title ([songs] true gives "song title"); collections keep the criterion
/// that names them.
String typeAheadWhat(
  AppLocalizations l10n,
  SortCriterion sort, {
  required bool songs,
}) {
  final text = switch (sort) {
    SortCriterion.title ||
    SortCriterion.artist ||
    SortCriterion.album ||
    SortCriterion.name => true,
    _ => false,
  };
  if (!text) {
    return songs
        ? l10n.libraryTypeAheadSongTitle
        : sortCriterionLabel(l10n, SortCriterion.title).toLowerCase();
  }
  return sortCriterionLabel(l10n, sort).toLowerCase();
}

/// The hint line under a type-ahead: found or not found.
String Function(String prefix, bool found) typeAheadTip(
  AppLocalizations l10n,
  String what,
) =>
    (prefix, found) => found
    ? l10n.libraryTypeAheadFound(what, prefix)
    : l10n.libraryTypeAheadNone(what, prefix);

/// Index of the first of [sorted] whose folded name starts with the folded
/// [prefix], or -1 (also when [prefix] folds to nothing). [foldedNameOf] must
/// return the exact string the list is sorted by (`sortKeyOf(name)`, a
/// `NaturalKey.folded`), so a jump lands where scrolling would.
int firstIndexWithPrefix<T>(
  List<T> sorted,
  String prefix,
  String Function(T item) foldedNameOf,
) {
  final folded = sortForm(prefix);
  if (folded.isEmpty) return -1;
  for (var i = 0; i < sorted.length; i++) {
    if (foldedNameOf(sorted[i]).startsWith(folded)) return i;
  }
  return -1;
}

/// A `KFastScroller.onTypeAhead` over an in-memory sorted list, read on each
/// call (the list may have changed); [offset] is the list's first global row
/// (a folder tree with songs after its subfolders). Null when nothing matches.
Future<int?> Function(String prefix) collectionTypeAhead<T>(
  List<T> Function() sorted,
  String Function(T item) foldedNameOf, {
  int offset = 0,
}) => (prefix) async {
  final i = firstIndexWithPrefix(sorted(), prefix, foldedNameOf);
  return i < 0 ? null : offset + i;
};
