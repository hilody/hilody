import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';

import '../tokens/k_layout.dart';
import '../tokens/k_space.dart';
import 'collections/k_filter_field.dart';
import 'k_busy_modal_scope.dart';
import 'k_gap.dart';
import 'k_modal_close_once.dart';
import 'k_row_edges.dart';
import 'k_sheet_discard_guard.dart';
import 'multi_selection_model.dart';
import 'multi_selection_parts.dart';
import 'multi_selection_rows.dart';
import 'picker_footer.dart';
import 'selection_picker.dart';

export 'multi_selection_parts.dart' show MultiSelectionAction;

/// The one multi-select body: header, optional filter, the scrolling rows and
/// a footer with cancel / confirm. [MultiSelectionSheet] and
/// `showMultiSelectionPicker` are thin frames around it.
///
/// Row order: [banner], select-all, [pinned] rows, a divider (only while a
/// pinned row is visible and a row or the empty note follows), rows added by the
/// [headerAction] button of the header (newest first), [options], the empty
/// note or the filter's no-match line, [listFooter].
///
/// Picks are never pruned: a pick whose option is filtered out, reloaded away
/// or disabled is kept and comes back with the option, but select-all, the
/// confirm label and the result only count picks that have a currently
/// enabled option. Values that appear in [initial] after the first build are
/// chosen once.
class MultiSelectionBody<T> extends StatefulWidget {
  const MultiSelectionBody({
    super.key,
    required this.options,
    required this.title,
    this.confirmLabel,
    this.cancelLabel,
    this.pinned = const [],
    this.subtitle,
    this.emptyNote,
    this.banner,
    this.listFooter,
    this.footerNote,
    this.selectAllLabel,
    this.selectedCountLabel,
    this.minSelected = 0,
    this.minSelectedNote,
    this.onChanged,
    this.initial = const {},
    this.headerAction,
    this.filter,
    this.confirm,
    this.confirmTimeout,
    this.canConfirm,
    this.onBusyChanged,
    this.footerBorder = false,
    this.dense = false,
    this.askDiscard,
  }) : assert(
         onChanged != null || (confirmLabel != null && cancelLabel != null),
         'confirmLabel and cancelLabel are required unless onChanged is set',
       );

  final List<SelectionOption<T>> options;
  final List<SelectionOption<T>> pinned;
  final Widget title;
  final Widget? subtitle;
  final Widget? emptyNote;

  /// Above the rows, scrolls with them.
  final Widget? banner;

  /// After the rows (or the empty note), scrolls with them.
  final Widget? listFooter;

  /// Left of the buttons in the fixed footer.
  final Widget Function(BuildContext context, Set<T> selected)? footerNote;
  final String? selectAllLabel;
  final String Function(int n, int total)? selectedCountLabel;

  /// Fewest enabled options that must stay chosen. At the minimum the chosen
  /// rows are locked (dimmed, [minSelectedNote] added to their subtitle) and
  /// select-all is off while everything is chosen. 0 = no minimum.
  final int minSelected;

  /// Caller's words for a locked row ("keep at least one").
  final String? minSelectedNote;

  /// Live mode: told the chosen set after every tap, and the footer (cancel /
  /// confirm) is left out, so a tap is the whole action. The sheet closes by
  /// itself (drag, Back, tap outside).
  final ValueChanged<Set<T>>? onChanged;

  /// Footer button labels; required unless the body is live ([onChanged]).
  final String Function(Set<T> selected)? confirmLabel;
  final String? cancelLabel;
  final Set<T> initial;
  final MultiSelectionAction<T>? headerAction;
  final MultiSelectionFilter? filter;
  final Future<bool> Function(Set<T> selected)? confirm;
  final Duration? confirmTimeout;
  final bool Function(Set<T> selected)? canConfirm;

  /// Notifies the enclosing modal host when a bounded [confirm] starts or ends
  /// so drags, Back, Esc and scrim taps are locked while saving.
  final ValueChanged<bool>? onBusyChanged;

  /// Draws a line above the footer.
  final bool footerBorder;

  /// Dense rows (40 dp), as in dropdowns: for panels anchored to a row.
  final bool dense;

  /// Asked before a drag closes the sheet on a changed choice; true drops it.
  /// Null closes at once. Not used in live mode.
  final Future<bool> Function(BuildContext context)? askDiscard;

  @override
  State<MultiSelectionBody<T>> createState() => _MultiSelectionBodyState<T>();
}

class _MultiSelectionBodyState<T> extends State<MultiSelectionBody<T>>
    with KModalCloseOnce<MultiSelectionBody<T>> {
  /// Below this height (e.g. a landscape sheet with the soft keyboard up) the
  /// header and filter scroll with the rows to make room for the footer.
  static const double _minPinnedHeight = 240;

  /// A screen lower than this (a phone in landscape) needs that height per
  /// unit of text scale: large text leaves the pinned list no room.
  static const double _shortScreen = 480;

  late final Set<T> _chosen = {...widget.initial};
  final List<SelectionOption<T>> _added = [];
  final TextEditingController _filter = TextEditingController();
  final GlobalKey _filterKey = GlobalKey();
  final FocusNode _confirmFocus = FocusNode(debugLabel: 'confirm');
  final ScrollController _scroll = ScrollController();
  String _query = '';
  bool _busy = false;
  bool _actionRunning = false;
  bool _created = false;

  void _setBusy(bool value) {
    if (_busy == value) return;
    setState(() => _busy = value);
    widget.onBusyChanged?.call(value);
  }

  @override
  void didUpdateWidget(MultiSelectionBody<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _chosen.addAll(widget.initial.difference(oldWidget.initial));
  }

  @override
  void dispose() {
    _filter.dispose();
    _scroll.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  MultiSelectionView<T> _view() => MultiSelectionView<T>(
    pinned: widget.pinned,
    added: _added,
    options: widget.options,
    chosen: _chosen,
    query: _query,
    filter: widget.filter,
    hasBanner: widget.banner != null,
    hasEmptyNote: widget.emptyNote != null,
    hasListFooter: widget.listFooter != null,
    hasSelectAll: widget.selectAllLabel != null,
    minSelected: widget.minSelected,
  );

  void _toggle(T value) {
    var changed = true;
    setState(() {
      if (_chosen.add(value)) return;
      if (_view().isLocked(value)) {
        changed = false;
        return;
      }
      _chosen.remove(value);
    });
    if (changed) widget.onChanged?.call({..._view().picks});
  }

  void _toggleAll() {
    var changed = true;
    setState(() {
      final view = _view();
      final enabled = view.enabledValues;
      if (enabled.every(_chosen.contains)) {
        if (view.selectAllLocked) {
          changed = false;
          return;
        }
        _chosen.removeAll(enabled);
      } else {
        _chosen.addAll(enabled);
      }
    });
    if (changed) widget.onChanged?.call({..._view().picks});
  }

  Future<void> _runAction() async {
    final action = widget.headerAction;
    if (action == null || _actionRunning || _busy) return;
    setState(() => _actionRunning = true);
    SelectionOption<T>? created;
    try {
      created = await action.onPressed(context);
    } finally {
      if (mounted) setState(() => _actionRunning = false);
    }
    if (!mounted || created == null) return;
    final option = created;
    _created = true;
    final before = {..._view().picks};
    setState(() {
      if (!_view().allRows.any((o) => o.value == option.value)) {
        _added.insert(0, option);
      }
      _chosen.add(option.value);
      // A typed filter could hide the new row: show the whole list, from the
      // top.
      _filter.clear();
      _query = '';
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (widget.onChanged != null) {
      final after = {..._view().picks};
      final changed =
          before.length != after.length ||
          !before.containsAll(after) ||
          !after.containsAll(before);
      if (changed) widget.onChanged!(after);
    }
  }

  Future<void> _confirm() async {
    // Two activations can arrive before the next frame disables the button.
    if (_busy) return;
    final picks = _view().picks;
    final confirm = widget.confirm;
    if (confirm == null) {
      requestModalClose(picks);
      return;
    }
    final hadFocus = _confirmFocus.hasFocus;
    _setBusy(true);
    final ok = await runBoundedConfirm(
      () => confirm(picks),
      widget.confirmTimeout,
    );
    if (mounted) _setBusy(false);
    if (ok && mounted) {
      requestModalClose(picks);
    } else if (hadFocus && mounted) {
      // The disabled button dropped focus; give it back once it is enabled.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _confirmFocus.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = _view();
    final picks = view.picks;
    final canGo = picks.isNotEmpty && (widget.canConfirm?.call(picks) ?? true);
    final label = widget.confirmLabel?.call(picks) ?? '';
    final scheme = Theme.of(context).colorScheme;
    final modalBusy = _busy || KBusyModalScope.of(context);
    Widget buildRow(BuildContext context, int i) => buildMultiEntry<T>(
      context,
      view: view,
      selectAllLabel: widget.selectAllLabel,
      selectedCountLabel: widget.selectedCountLabel,
      minSelectedNote: widget.minSelectedNote,
      banner: widget.banner,
      emptyNote: widget.emptyNote,
      listFooter: widget.listFooter,
      index: i,
      busy: modalBusy,
      onToggle: _toggle,
      onToggleAll: _toggleAll,
      dense: widget.dense,
    );
    // A media row carries its own gap below.
    Widget buildSeparator(BuildContext _, int i) =>
        view.entries[i].option?.mediaTitle != null
        ? const SizedBox.shrink()
        : const KGap(KSpace.x1);
    final header = MultiSelectionHeader(
      compact: widget.dense,
      busy: modalBusy,
      title: widget.title,
      subtitle: widget.subtitle,
      action: widget.headerAction,
      onAction: modalBusy || _actionRunning ? null : _runAction,
    );
    final filterField = widget.filter == null
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x4,
              KSpace.x1,
              KSpace.x4,
              KSpace.x1,
            ),
            child: KFilterField(
              key: _filterKey,
              controller: _filter,
              hint: widget.filter!.hint,
              autofocus: false,
              persistent: true,
              onChanged: (text) => setState(() => _query = text),
              onClose: () {},
            ),
          );
    final footer = widget.onChanged != null
        ? null
        : PickerFooter(
            border: widget.footerBorder,
            note: widget.footerNote?.call(context, picks),
            buttons: [
              TextButton(
                onPressed: modalBusy ? null : () => requestModalClose(),
                child: Text(widget.cancelLabel ?? ''),
              ),
              FilledButton(
                focusNode: _confirmFocus,
                // Busy: disabled for the semantics and the keyboard, but it
                // keeps the filled look under the progress ring.
                onPressed: canGo && !modalBusy ? _confirm : null,
                style: _busy
                    ? FilledButton.styleFrom(
                        disabledBackgroundColor: scheme.primary,
                        disabledForegroundColor: scheme.onPrimary,
                      )
                    : null,
                child: _busy ? BusyButtonLabel(label: label) : Text(label),
              ),
            ],
          );
    final minPinned = MediaQuery.sizeOf(context).height < _shortScreen
        ? _minPinnedHeight *
              math.max(1, MediaQuery.textScalerOf(context).scale(14) / 14)
        : _minPinnedHeight;
    final body = PopScope(
      canPop: !modalBusy,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < minPinned;
          final scrollFooter =
              compact &&
              (!kHostIsSheet(context) ||
                  constraints.maxHeight < KLayout.minTarget * 2);
          const padding = EdgeInsets.symmetric(vertical: KSpace.x2);
          final content = compact
              ? CustomScrollView(
                  controller: _scroll,
                  shrinkWrap: true,
                  slivers: [
                    SliverToBoxAdapter(child: header),
                    if (filterField != null)
                      SliverToBoxAdapter(child: filterField),
                    SliverPadding(
                      padding: padding,
                      sliver: SliverList.separated(
                        itemCount: view.entries.length,
                        separatorBuilder: buildSeparator,
                        itemBuilder: buildRow,
                      ),
                    ),
                    if (scrollFooter && footer != null)
                      SliverToBoxAdapter(child: footer),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    ?filterField,
                    Flexible(
                      child: ListView.separated(
                        controller: _scroll,
                        shrinkWrap: true,
                        padding: padding,
                        itemCount: view.entries.length,
                        separatorBuilder: buildSeparator,
                        itemBuilder: buildRow,
                      ),
                    ),
                  ],
                );
          if (footer == null || scrollFooter) return content;
          // keepHeight can leave spare space after filtering. Keep that
          // space below the last row and above the buttons.
          return Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(child: content),
              footer,
            ],
          );
        },
      ),
    );
    return KSheetDiscardGuard(
      needed:
          widget.onChanged == null &&
          widget.askDiscard != null &&
          (_created || !setEquals(_chosen, widget.initial)),
      ask: () => widget.askDiscard!(context),
      child: body,
    );
  }
}
