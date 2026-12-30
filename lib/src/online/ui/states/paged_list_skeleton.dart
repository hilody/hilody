import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import 'skeleton_title_bar.dart';
import '../../../library/ui/collections/album_tile.dart'
    show albumCardMaxWidth, albumCardSpacing;

/// What a more page draws while its first page loads, under the header: a
/// bar line and eight rows, or six grey tiles when the section showed cards
/// as a grid ([grid]), of the card they stand for ([kind]). No spinner. A
/// screen reader hears one "Đang tải".
/// A whole body (it scrolls, so pull-to-refresh still works).
class PagedListSkeleton extends StatelessWidget {
  const PagedListSkeleton({
    super.key,
    required this.grid,
    this.kind = KShelfSkeletonKind.playlist,
  });

  final bool grid;

  /// The card of the grid; one that is not known waits without a frame.
  /// Ignored without [grid].
  final KShelfSkeletonKind kind;

  static const int rows = 8;
  static const int tiles = 6;

  /// Keys for tests of the rendered layout.
  @visibleForTesting
  static const rowKey = ValueKey('paged-skeleton-row');
  @visibleForTesting
  static const tileKey = ValueKey('paged-skeleton-tile');

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: AppLocalizations.of(context).onlineLoading,
    child: ExcludeSemantics(
      child: CustomScrollView(
        slivers: grid ? _gridSlivers(context) : _rowSlivers(context),
      ),
    ),
  );

  List<Widget> _rowSlivers(BuildContext context) => [
    SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
            // Same height as the real play bar, so the rows do not jump.
            child: const SizedBox(
              height: KListSortFilterBar.height,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SkeletonTitleBar(fontSize: 14),
              ),
            ),
          ),
          KMediaCardSkeletonList(
            key: rowKey,
            rowCount: rows,
            horizontalPadding: libraryRowGutter(context),
          ),
        ],
      ),
    ),
  ];

  /// The grid of the real page (same columns), with grey tiles.
  List<Widget> _gridSlivers(BuildContext context) {
    return [
      SliverPadding(
        padding: const EdgeInsets.only(top: KSpace.x2),
        sliver: KCollectionGrid(
          itemCount: tiles,
          maxTileWidth: albumCardMaxWidth,
          spacing: albumCardSpacing,
          footerExtent: KGridCard.footerExtent(
            MediaQuery.textScalerOf(context),
            filled: kind == KShelfSkeletonKind.album,
          ),
          padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
          itemBuilder: (_, _) => KShelfSkeletonTile(key: tileKey, kind: kind),
        ),
      ),
    ];
  }
}
