import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/home/home_see_all_list.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../library/ui/selection/selection_inset.dart';

/// What a see-all page shows for the state of its list: nothing while the
/// first read runs, the empty sentence, the failure with a retry, or the loaded
/// rows with the next page asked for when the page scrolls near their end.
///
/// The caller draws the rows ([rows], slivers) and the empty text; this widget
/// owns the states around them, so the four pages read alike. A failure after
/// the first page keeps the rows and adds a notice with a retry under them.
class HomeSeeAllBody<K, T> extends StatelessWidget {
  const HomeSeeAllBody({
    super.key,
    required this.state,
    required this.onRetry,
    required this.onLoadNext,
    required this.emptyIcon,
    required this.emptyText,
    required this.rows,
  });

  final HomeSeeAllState<K, T> state;
  final VoidCallback onRetry;

  /// Asks for the next page; called when the loaded end is within one
  /// viewport of the visible area and more keys wait.
  final VoidCallback onLoadNext;
  final IconData emptyIcon;
  final String emptyText;

  /// The loaded rows as slivers, in the page's gutter.
  final List<Widget> Function(BuildContext context, List<T> rows) rows;

  bool _wantsMore(ScrollMetrics m) =>
      m.axis == Axis.vertical &&
      state.ready &&
      !state.loading &&
      !state.failed &&
      state.hasMore &&
      m.extentAfter < m.viewportDimension;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (!state.ready) {
      // First read running: nothing, so a short read never flashes a spinner.
      if (!state.failed) return const SizedBox.shrink();
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.x6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: KSpace.x3,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  l10n.libraryLoadFailed,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
              KErrorAction(label: l10n.libraryRetry, onPressed: onRetry),
            ],
          ),
        ),
      );
    }
    if (state.keys.isEmpty) {
      return KEmpty(aboveDock: true, icon: emptyIcon, message: emptyText);
    }
    // Metrics notifications cover a page that is short on a tall window (no
    // scrolling happens, yet the second page is wanted); scroll ones the rest.
    return NotificationListener<Notification>(
      onNotification: (n) {
        final metrics = n is ScrollMetricsNotification
            ? n.metrics
            : n is ScrollNotification
            ? n.metrics
            : null;
        if (metrics != null && _wantsMore(metrics)) onLoadNext();
        return false;
      },
      child: CustomScrollView(
        slivers: [
          ...rows(context, state.rows),
          if (state.failed)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  libraryGutter(context),
                  KSpace.x2,
                  libraryGutter(context),
                  KSpace.x3,
                ),
                child: KInlineNotice(
                  icon: KIcons.warning,
                  tone: KInlineNoticeTone.error,
                  message: l10n.libraryLoadFailed,
                  actionLabel: l10n.libraryRetry,
                  onAction: onRetry,
                ),
              ),
            ),
          const SelectionInsetSliver(),
        ],
      ),
    );
  }
}
