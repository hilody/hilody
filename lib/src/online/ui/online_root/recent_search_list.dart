import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/state/search_history/search_history_provider.dart';
import '../rows/query_row.dart';

/// "Tìm gần đây": the shared recent searches of the install's search pages.
///
/// Tap a row ([onOpen]) runs it, ↖ ([onFill]) sends it to the search box,
/// × removes it with an Undo toast, "Clear all" asks first. Empty history
/// shows the source's invitation to search. Full-width rows: the caller
/// gives no side padding on mobile.
class RecentSearchList extends ConsumerWidget {
  const RecentSearchList({
    super.key,
    required this.sourceName,
    required this.onOpen,
    required this.onFill,
    this.limit,
    this.onShowAll,
    this.showAllLabel,
    this.emptyIcon,
    this.emptyMessage,
    this.onLeaveRows,
  });

  final String sourceName;
  final ValueChanged<String> onOpen;
  final ValueChanged<String> onFill;

  /// Rows shown; null: all. With it set, the heading has no "Clear all" but
  /// [onShowAll] (labelled [showAllLabel]) when there are more.
  final int? limit;
  final VoidCallback? onShowAll;
  final String? showAllLabel;

  /// Replace the source's invitation of an empty history.
  final IconData? emptyIcon;
  final String? emptyMessage;

  /// The keyboard left the rows upwards (↑ on the first, the last one
  /// removed): back to the field.
  final VoidCallback? onLeaveRows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final entries = ref.watch(searchHistoryProvider).entries;
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: KSpace.x10),
        child: KEmpty(
          icon: emptyIcon ?? KIcons.online,
          message: emptyMessage ?? l10n.onlineRecentEmpty(sourceName),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(
          l10n.onlineRecentTitle,
          actionLabel: limit == null
              ? l10n.onlineClearAll
              : entries.length > limit!
              ? showAllLabel
              : null,
          destructive: limit == null,
          onAction: limit == null ? () => _clearAll(context, ref) : onShowAll,
        ),
        for (final q in entries.take(limit ?? entries.length))
          QueryRow(
            key: ValueKey(q),
            icon: KIcons.history,
            query: q,
            onTap: () => onOpen(q),
            onFill: () => onFill(q),
            onRemove: () {
              if (onLeaveRows != null) _moveFocusOff(context, entries, q);
              _remove(context, ref, q);
            },
            onUp: q == entries.first ? onLeaveRows : null,
          ),
      ],
    );
  }

  /// Before a focused row goes: its neighbour takes the focus.
  void _moveFocusOff(BuildContext context, List<String> entries, String q) {
    final focus = FocusManager.instance.primaryFocus;
    final row = focus?.context?.findAncestorWidgetOfExactType<QueryRow>();
    if (row?.query != q) return;
    final shown = entries.take(limit ?? entries.length).toList();
    if (shown.length == 1) {
      onLeaveRows!();
    } else {
      focus!.focusInDirection(
        q == shown.last ? TraversalDirection.up : TraversalDirection.down,
      );
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, String q) async {
    final l10n = AppLocalizations.of(context);
    // The messenger outlives this row, which is gone once the entry is.
    final messenger = ScaffoldMessenger.of(context);
    final history = ref.read(searchHistoryProvider.notifier);
    final int index;
    try {
      index = await history.remove(q);
    } on Object catch (e) {
      _logWriteFailed(e);
      return;
    }
    if (index < 0) return;
    showAppSnackBarOn(
      messenger,
      l10n.onlineRecentRemoved(q),
      actionLabel: l10n.libraryMenuUndo,
      onAction: () =>
          unawaited(history.restore(q, index).catchError(_logWriteFailed)),
    );
  }

  Future<void> _clearAll(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    // This list may be gone by the time the dialog answers.
    final history = ref.read(searchHistoryProvider.notifier);
    final ok = await confirmAction(
      context,
      title: l10n.onlineClearAllTitle,
      message: l10n.onlineClearAllBody,
      confirmLabel: l10n.onlineClearAll,
      destructive: true,
    );
    if (!ok) return;
    try {
      await history.clear();
    } on Object catch (e) {
      _logWriteFailed(e);
    }
  }
}

final _log = Logger('online.history');

/// A failed history write is logged by type only: the entries are private.
void _logWriteFailed(Object e) =>
    _log.warning('recent searches not saved: ${e.runtimeType}');

/// Title left, its action ("Clear all", "Show all") right, one row of at least 48 dp. Both share the
/// width when it is short (200 % text on 320 dp): the title ellipsizes and
/// the button label wraps to a second line, so nothing overflows.
class _Heading extends StatelessWidget {
  const _Heading(
    this.text, {
    required this.actionLabel,
    required this.destructive,
    required this.onAction,
  }) : super(key: const ValueKey('online-recent-heading'));

  final String text;
  final String? actionLabel;
  final bool destructive;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: desktop ? KSpace.x3 : KSpace.x4,
        end: KSpace.x2,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Semantics(
                header: true,
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            if (actionLabel case final label?)
              Flexible(
                child: TextButton(
                  style: destructive
                      ? TextButton.styleFrom(foregroundColor: scheme.error)
                      : null,
                  onPressed: onAction,
                  child: Text(label, textAlign: TextAlign.center),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
