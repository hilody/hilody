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

  @override
  Widget build(BuildContext context) {
    final gutter = libraryGutter(context);
    final scaler = MediaQuery.textScalerOf(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final tile = desktop ? 150.0 : 128.0;
    return Semantics(
      container: true,
      label: AppLocalizations.of(context).onlineLoading,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SectionTitle(gutter: gutter),
            for (var i = 0; i < rows; i++)
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: libraryRowGutter(context),
                ),
                child: SizedBox(
                  height: KMediaCard.extentOf(scaler),
                  child: const KMediaCard(title: '', loading: true),
                ),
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
    final bar = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.12);
    return SizedBox(
      width: side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: side,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: bar,
                borderRadius: KMediaCard.coverRadius,
              ),
            ),
          ),
          const KGap(KSpace.x2),
          const KSkeletonLine(fontSize: 14, widthFactor: 0.8),
          const KSkeletonLine(fontSize: 12, widthFactor: 0.5),
        ],
      ),
    );
  }
}
