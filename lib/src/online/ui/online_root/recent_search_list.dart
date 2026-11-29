import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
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
        _Heading(l10n.onlineRecentTitle),
        for (final q in entries)
          QueryRow(
            key: ValueKey(q),
            icon: KIcons.history,
            query: q,
            onTap: () => onOpen(q),
            onFill: () => onFill(q),
            onRemove: () => _remove(context, ref, q),
          ),
        Padding(
          padding: const EdgeInsets.only(top: KSpace.x2, bottom: KSpace.x4),
          child: Center(
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => _clearAll(context, ref),
              child: Text(l10n.onlineClearAll),
            ),
          ),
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
    final ok = await confirmAction(
      context,
      title: l10n.onlineClearAllTitle,
      message: l10n.onlineClearAllBody,
      confirmLabel: l10n.onlineClearAll,
      destructive: true,
    );
    if (!ok) return;
    try {
      await ref.read(searchHistoryProvider.notifier).clear();
    } on Object catch (e) {
      _logWriteFailed(e);
    }
  }
}

final _log = Logger('online.history');

/// A failed history write is logged by type only: the entries are private.
void _logWriteFailed(Object e) =>
    _log.warning('recent searches not saved: ${e.runtimeType}');

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    return Padding(
      padding: EdgeInsets.only(left: desktop ? KSpace.x3 : KSpace.x4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }
}
