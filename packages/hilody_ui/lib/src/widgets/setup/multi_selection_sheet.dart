import 'package:material_ui/material_ui.dart';

import '../multi_selection_body.dart';
import '../selection_picker.dart';

/// Multi-choice sheet body (one [SelectionRow] per option, check on the right,
/// footer with cancel and confirm, or live with `onChanged`), rendered by the
/// same `MultiSelectionBody` as `showMultiSelectionPicker`. Show it with
/// `showKSheet`. Use it directly when
/// the options change while the sheet is open (a list that loads, reloads or is
/// rescanned): rebuild it with the new [options] and it keeps its state.
///
/// Picks are never pruned: a pick whose option disappears (a reload frame) is
/// kept and comes back with the option, but the select-all row, the confirm
/// label and the result only count picks that have a currently enabled option.
/// Values that appear in [initial] after the first build are chosen once (the
/// user can untick them).
class MultiSelectionSheet<T> extends StatelessWidget {
  const MultiSelectionSheet({
    super.key,
    required this.options,
    required this.title,
    this.confirmLabel,
    this.cancelLabel,
    this.subtitle,
    this.emptyNote,
    this.banner,
    this.footerNote,
    this.selectAllLabel,
    this.selectedCountLabel,
    this.minSelected = 0,
    this.minSelectedNote,
    this.onChanged,
    this.initial = const {},
  });

  final List<SelectionOption<T>> options;
  final Widget title;
  final Widget? subtitle;
  final Widget? emptyNote;

  /// Above the list, scrolls with it.
  final Widget? banner;

  /// After the list (or [emptyNote]), scrolls with it.
  final Widget? footerNote;
  final String? selectAllLabel;
  final String Function(int n, int total)? selectedCountLabel;

  /// See [MultiSelectionBody.minSelected].
  final int minSelected;
  final String? minSelectedNote;

  /// Live mode, see [MultiSelectionBody.onChanged]: no footer, every tap is
  /// reported. [confirmLabel] and [cancelLabel] are then optional (unused).
  final ValueChanged<Set<T>>? onChanged;
  final String Function(int n)? confirmLabel;
  final String? cancelLabel;
  final Set<T> initial;

  @override
  Widget build(BuildContext context) => MultiSelectionBody<T>(
    options: options,
    title: title,
    subtitle: subtitle,
    emptyNote: emptyNote,
    banner: banner,
    listFooter: footerNote,
    selectAllLabel: selectAllLabel,
    selectedCountLabel: selectedCountLabel,
    minSelected: minSelected,
    minSelectedNote: minSelectedNote,
    onChanged: onChanged,
    confirmLabel: confirmLabel == null
        ? null
        : (picked) => confirmLabel!(picked.length),
    cancelLabel: cancelLabel,
    initial: initial,
  );
}
