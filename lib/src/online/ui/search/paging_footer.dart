import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../state/search/online_search_state.dart';

/// Below the last row: "Đang tải thêm…" while more pages can come. Nothing
/// at the end of the list; a failed page gets its notice with the failure
/// states.
class PagingFooter extends StatelessWidget {
  const PagingFooter({super.key, required this.results});

  final SearchResults results;

  @override
  Widget build(BuildContext context) {
    if (results.next == null || results.paging is PagingFailed) {
      return const SizedBox.shrink();
    }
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
