import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';

/// While the first page loads: the hero as grey bars and rows of the same
/// size as the loaded ones, on the same two-column layout. No spinner; a
/// screen reader hears one "Đang tải".
class DetailSkeleton extends StatelessWidget {
  const DetailSkeleton({super.key, this.circle = false, this.numbered = false});

  /// The loaded rows are numbered (an album or playlist page; not an artist's
  /// top songs), so in the column number style the skeleton rows start with
  /// an empty number column and nothing shifts when they load.
  final bool numbered;

  /// An artist page: the cover bar is round, like the loaded photo.
  final bool circle;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: AppLocalizations.of(context).onlineLoading,
    child: ExcludeSemantics(
      child: KDetailLayout(
        header: _HeroBars(circle: circle),
        slivers: [
          SliverToBoxAdapter(
            child: KMediaCardSkeletonList(
              rowCount: 6,
              numbered: numbered,
              horizontalPadding: libraryRowGutter(context),
            ),
          ),
        ],
      ),
    ),
  );
}

class _HeroBars extends StatelessWidget {
  const _HeroBars({required this.circle});

  final bool circle;

  static const _lines = [
    KSkeletonLine(fontSize: 22, widthFactor: 0.7),
    KSkeletonLine(fontSize: 16, widthFactor: 0.5),
    KSkeletonLine(fontSize: 14, widthFactor: 0.6),
  ];

  @override
  Widget build(BuildContext context) {
    final wide = KDetailLayout.isWide(context);
    // Same sizes as the loaded hero: the wide column's cover (a round photo
    // is inset), or the narrow 132 dp cover beside the lines.
    final side = wide
        ? KDetailLayout.columnWidth - (circle ? KSpace.x4 * 2 : 0)
        : KDetailHero.coverSize;
    final radius = circle
        ? BorderRadius.circular(side / 2)
        : wide
        ? BorderRadius.zero
        : KDetailHero.narrowCoverRadius;
    final cover = KCover.loading(size: side, radius: radius);
    if (wide) {
      return SizedBox(
        width: KDetailLayout.columnWidth,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            circle ? KSpace.x4 : 0,
            circle ? KSpace.x4 : 0,
            circle ? KSpace.x4 : 0,
            KSpace.x4,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cover,
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: circle ? 0 : KSpace.x4,
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _lines,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x4,
        KSpace.x2,
        KSpace.x4,
        KSpace.x3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            spacing: KSpace.x4,
            children: [
              cover,
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _lines,
                ),
              ),
            ],
          ),
          const KGap(KSpace.x3),
          const KSkeletonLine(fontSize: 14, widthFactor: 1),
          const KSkeletonLine(fontSize: 14, widthFactor: 1),
          const KSkeletonLine(fontSize: 14, widthFactor: 0.6),
        ],
      ),
    );
  }
}

/// The answer has no rows and no section with content: one sentence under
/// the header, no hero, no button.
class DetailEmptyView extends StatelessWidget {
  const DetailEmptyView({super.key});

  @override
  Widget build(BuildContext context) => KEmpty(
    aboveDock: true,
    icon: KIcons.musicOff,
    message: AppLocalizations.of(context).onlineDetailEmpty,
  );
}
