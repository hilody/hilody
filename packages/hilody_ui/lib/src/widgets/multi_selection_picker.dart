import 'package:material_ui/material_ui.dart';

import '../tokens/k_layout.dart';
import 'anchored_panel_layout.dart';
import 'multi_selection_body.dart';
import 'multi_selection_model.dart' show MultiSelectionFilter;
import 'picker_frame.dart';
import 'selection_picker.dart';

export 'multi_selection_body.dart' show MultiSelectionAction;

/// Largest height of the desktop dialog.
const double _dialogMaxHeight = 620;

/// Multi-choice picker with fixed header and footer and scrolling rows.
/// Mobile: a content-sized sheet with the standard expansion stops. Desktop: a dialog
/// [KLayout.dialog] wide, at most 620 tall. Resolves to the chosen values, or
/// null on cancel, Back or a tap outside.
///
/// Rows, top to bottom: [pinned] options, a divider (only while a pinned row
/// shows and a row or [emptyNote] follows), rows added by the [headerAction]
/// button of the header (selected, newest first), then [options]. Icon options show a tinted row and
/// a plain tick on the right; text options a [KCheckMark] at the start. The
/// tristate "select all" first row exists only with [selectAllLabel] (and at
/// least two enabled options); its subtitle is [selectedCountLabel]. It acts
/// on every enabled row, whether the filter shows it or not.
///
/// [filter] non-null adds a filter field (not focused on open) that
/// matches [SelectionOption.filterText] with [MultiSelectionFilter.matcher]; rows it hides stay chosen.
///
/// Confirm is on only while something is chosen and [canConfirm] (when given)
/// agrees. [confirm] runs before closing: while it runs the confirm button
/// shows a progress ring and the buttons, the rows and every way to pop are
/// blocked. `false` (or running past [confirmTimeout]; the late answer is
/// ignored) unblocks with the same ticks; `true` closes with the set.
/// [confirmTimeout] null means the caller bounds its own [confirm].
///
/// [askDiscard] runs before a drag closes the mobile sheet on a changed choice:
/// true drops the choice, false keeps the picker open.
///
/// With [onChanged] the picker is live: no footer, every tap reports the
/// chosen set, [cancelLabel] / [confirmLabel] / [footerNote] are not needed
/// and the future resolves to null on close. [minSelected] locks the last
/// chosen rows ([minSelectedNote] is added to their subtitle). On desktop
/// [anchor] opens a panel under that row ([anchorAlign] picks the aligned
/// edge, `end` for Settings rows); without it, a centred dialog.
Future<Set<T>?> showMultiSelectionPicker<T>(
  BuildContext context, {
  required Widget title,
  required List<SelectionOption<T>> options,
  Widget Function(BuildContext context, Set<T> selected)? footerNote,
  String? cancelLabel,
  String Function(Set<T> selected)? confirmLabel,
  Widget? subtitle,
  Set<T> initial = const {},
  String? selectAllLabel,
  String Function(int n, int total)? selectedCountLabel,
  int minSelected = 0,
  String? minSelectedNote,
  List<SelectionOption<T>> pinned = const [],
  MultiSelectionAction<T>? headerAction,
  Widget? emptyNote,
  MultiSelectionFilter? filter,
  Future<bool> Function(Set<T> selected)? confirm,
  Duration? confirmTimeout = const Duration(seconds: 10),
  bool Function(Set<T> selected)? canConfirm,
  ValueChanged<Set<T>>? onChanged,
  GlobalKey? anchor,
  KAnchorAlign anchorAlign = KAnchorAlign.start,
  bool stacked = false,
  Future<bool> Function(BuildContext context)? askDiscard,
}) {
  final busy = ValueNotifier<bool>(false);
  var disposed = false;
  void setBusy(bool value) {
    if (!disposed) busy.value = value;
  }

  return showPickerFrame<Set<T>>(
    context,
    anchor: anchor,
    anchorAlign: anchorAlign,
    stacked: stacked,
    dialogMaxWidth: KLayout.dialog,
    dialogMaxHeight: _dialogMaxHeight,
    keepHeight: filter != null,
    busy: busy,
    // Fixed width: the rows live in a lazy list, which cannot report an
    // intrinsic width.
    panelConstraints: const BoxConstraints.tightFor(
      width: KLayout.anchoredPickerMaxWidth,
    ).enforce(const BoxConstraints(maxHeight: _dialogMaxHeight)),
    body: (ctx, {bool compact = false}) => MultiSelectionBody<T>(
      title: title,
      subtitle: subtitle,
      options: options,
      pinned: pinned,
      initial: initial,
      headerAction: headerAction,
      emptyNote: emptyNote,
      filter: filter,
      footerNote: footerNote,
      selectAllLabel: selectAllLabel,
      selectedCountLabel: selectedCountLabel,
      minSelected: minSelected,
      minSelectedNote: minSelectedNote,
      onChanged: onChanged,
      cancelLabel: cancelLabel,
      confirmLabel: confirmLabel,
      confirm: confirm,
      confirmTimeout: confirmTimeout,
      canConfirm: canConfirm,
      askDiscard: askDiscard,
      onBusyChanged: setBusy,
      footerBorder: true,
      dense: compact,
    ),
  ).whenComplete(() {
    disposed = true;
    busy.dispose();
  });
}
