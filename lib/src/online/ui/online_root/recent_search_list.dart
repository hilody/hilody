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
  });

  final String sourceName;
  final ValueChanged<String> onOpen;
  final ValueChanged<String> onFill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final entries = ref.watch(searchHistoryProvider).entries;
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: KSpace.x10),
        child: KEmpty(
          icon: KIcons.online,
          message: l10n.onlineRecentEmpty(sourceName),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(
          l10n.onlineRecentTitle,
          clearLabel: l10n.onlineClearAll,
          onClearAll: () => _clearAll(context, ref),
        ),
        for (final q in entries)
          QueryRow(
            key: ValueKey(q),
            icon: KIcons.history,
            query: q,
            onTap: () => onOpen(q),
            onFill: () => onFill(q),
            onRemove: () => _remove(context, ref, q),
          ),
      ],
    );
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

/// Title left, "Clear all" right, one row of at least 48 dp. Both share the
/// width when it is short (200 % text on 320 dp): the title ellipsizes and
/// the button label wraps to a second line, so nothing overflows.
class _Heading extends StatelessWidget {
  const _Heading(
    this.text, {
    required this.clearLabel,
    required this.onClearAll,
  }) : super(key: const ValueKey('online-recent-heading'));

  final String text;
  final String clearLabel;
  final VoidCallback onClearAll;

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
            Flexible(
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: scheme.error),
                onPressed: onClearAll,
                child: Text(clearLabel, textAlign: TextAlign.center),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
