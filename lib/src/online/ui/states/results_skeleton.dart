import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';

/// What the results page draws while the first page loads, below the real
/// heading: a section title, five rows and a shelf, all grey bars. No
/// spinner. A screen reader hears one "Đang tải".
class ResultsSkeleton extends StatelessWidget {
  const ResultsSkeleton({super.key});

  static const int rows = 5;

  /// Keys for tests of the rendered sizes.
  @visibleForTesting
  static const rowKey = ValueKey('online-skeleton-row');
  @visibleForTesting
  static const tileKey = ValueKey('online-skeleton-tile');

  @override
  Widget build(BuildContext context) {
    final gutter = libraryGutter(context);
    final scaler = MediaQuery.textScalerOf(context);
    // Mockup `.olsk`: shelf cards are 140 on both shells.
    const tile = 140.0;
    return Semantics(
      container: true,
      label: AppLocalizations.of(context).onlineLoading,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SectionTitle(gutter: gutter),
            // The library's loading rows, same inset and size as its lists.
            KMediaCardSkeletonList(
              key: rowKey,
              rowCount: rows,
              horizontalPadding: libraryRowGutter(context),
            ),
            const KGap(KSpace.x3),
            _SectionTitle(gutter: gutter),
            SizedBox(
              height: tile + KGridCard.footerExtent(scaler),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.symmetric(horizontal: gutter),
                itemCount: 5,
                separatorBuilder: (_, _) => const KGap(KSpace.x3),
                itemBuilder: (_, _) => _ShelfTile(side: tile),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.gutter});

  final double gutter;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: gutter),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: KLayout.minTarget),
      child: const KSkeletonLine(fontSize: 16, widthFactor: 0.3),
    ),
  );
}

class _ShelfTile extends StatelessWidget {
  const _ShelfTile({required this.side});

  final double side;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      key: ResultsSkeleton.tileKey,
      width: side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: side,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: KMediaCard.coverRadius,
              ),
            ),
          ),
          const KGap(KSpace.x2),
          KSkeletonLine(
            fontSize: 14,
            widthFactor: 0.8,
            color: scheme.surfaceContainerHighest,
          ),
          KSkeletonLine(
            fontSize: 12,
            widthFactor: 0.5,
            color: scheme.surfaceContainerHighest,
          ),
        ],
      ),
    );
  }
}
