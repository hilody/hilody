import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../state/search/online_search_controller.dart' show SearchKey;
import '../../state/search/online_search_state.dart';
import '../states/failure_style.dart';
import '../states/online_failure_band.dart';

/// Below the last row: "Đang tải thêm…" while more pages can come, the
/// failure of a page (the title and its action, rows kept) when one failed,
/// nothing at the end of the list.
class PagingFooter extends StatelessWidget {
  const PagingFooter({
    super.key,
    required this.results,
    required this.searchKey,
    required this.sourceName,
    required this.onRetry,
    this.failedMessage,
  });

  final SearchResults results;
  final SearchKey searchKey;
  final String sourceName;
  final VoidCallback onRetry;

  /// Replaces the failure's own text in the compact band (detail pages say
  /// "Không tải được trang tiếp theo.", as the flat tabs do).
  final String? failedMessage;

  @override
  Widget build(BuildContext context) {
    final paging = results.paging;
    if (paging is PagingFailed) {
      // A gone plugin leaves the page. A 429 also has the strip on top of
      // the rows; the footer keeps its countdown action (same `retryAt`).
      if (failureStyleOf(paging.failure.kind) ==
          OnlineFailureStyle.pluginMissing) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.all(KSpace.x4),
        child: OnlineFailureBand(
          compact: true,
          compactMessage: failedMessage,
          failure: paging.failure,
          retryAt: paging.retryAt,
          span: paging.span,
          installId: searchKey.installId,
          sourceName: sourceName,
          onRetry: onRetry,
        ),
      );
    }
    if (results.next == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.all(KSpace.x4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: KSpace.x2,
          children: [
            Icon(
              KIcons.rescan,
              size: KIconSize.sm,
              color: scheme.onSurfaceVariant,
            ),
            Flexible(
              child: Text(
                AppLocalizations.of(context).onlineLoadingMore,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
