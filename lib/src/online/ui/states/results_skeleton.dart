import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import 'shelf_skeleton_row.dart';
import 'skeleton_title_bar.dart';

/// What the results page draws while the first page loads, below the real
/// heading: a section title, five rows and a shelf, all grey bars. No
/// spinner. A screen reader hears one "Đang tải".
class ResultsSkeleton extends StatelessWidget {
  const ResultsSkeleton({super.key, this.narrowColumn = false});

  /// The page sits in a narrow centred column on desktop: its title bars
  /// stay a share of the width, as they are on mobile.
  final bool narrowColumn;

  static const int rows = 5;

  /// Keys for tests of the rendered sizes.
  @visibleForTesting
  static const rowKey = ValueKey('online-skeleton-row');

  @override
  Widget build(BuildContext context) {
    final gutter = libraryGutter(context);
    return Semantics(
      container: true,
      label: AppLocalizations.of(context).onlineLoading,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SectionTitle(gutter: gutter, shareOfWidth: narrowColumn),
            // The library's loading rows, same inset and size as its lists.
            KMediaCardSkeletonList(
              key: rowKey,
              rowCount: rows,
              horizontalPadding: libraryRowGutter(context),
            ),
            const KGap(KSpace.x3),
            _SectionTitle(gutter: gutter, shareOfWidth: narrowColumn),
            const ShelfSkeletonRow(withText: true),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.gutter, required this.shareOfWidth});

  final double gutter;
  final bool shareOfWidth;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: gutter),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: KLayout.minTarget),
      child: SkeletonTitleBar(fontSize: 16, alwaysShareOfWidth: shareOfWidth),
    ),
  );
}
