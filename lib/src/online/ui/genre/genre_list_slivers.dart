import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/contract/genre_list.dart';
import '../search/online_locations.dart';

const _mobileMinTile = 150.0;
const _desktopMinTile = 200.0;

/// The grid of a group: a title (a titled group) over its tiles, in the
/// order the plugin gave them. The untitled group has no title.
List<Widget> genreGroupSlivers(
  BuildContext context,
  String installId,
  GenreList list,
) {
  final gutter = libraryGutter(context);
  final scaler = MediaQuery.textScalerOf(context);
  final scheme = Theme.of(context).colorScheme;
  return [
    for (final group in list.groups) ...[
      if (group.title != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(gutter, KSpace.x2, gutter, KSpace.x2),
            child: Semantics(
              header: true,
              child: Text(
                group.title!,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      KCollectionGrid(
        itemCount: group.genres.length,
        mobileMinTileWidth: _mobileMinTile,
        desktopMinTileWidth: _desktopMinTile,
        tileAspect: 0,
        footerExtent: KDotTile.extentOf(scaler),
        spacing: KSpace.x2,
        padding: EdgeInsets.fromLTRB(
          gutter,
          group.title == null ? KSpace.x2 : 0,
          gutter,
          KSpace.x2,
        ),
        itemBuilder: (context, i) {
          final genre = group.genres[i];
          return KDotTile(
            label: genre.title,
            color: genre.color,
            onTap: () => context.push<void>(
              OnlineLocations.genre(installId, genre.call.input),
              extra: genre,
            ),
          );
        },
      ),
    ],
  ];
}

/// What the page draws while the list loads: a grey group title and six grey
/// tiles. No spinner.
List<Widget> genreListSkeletonSlivers(BuildContext context, String label) {
  final gutter = libraryGutter(context);
  final scaler = MediaQuery.textScalerOf(context);
  return [
    SliverToBoxAdapter(
      child: Semantics(
        container: true,
        label: label,
        child: ExcludeSemantics(
          child: Padding(
            padding: EdgeInsets.fromLTRB(gutter, KSpace.x2, gutter, KSpace.x2),
            child: const KSkeletonLine(fontSize: 14, widthFactor: 0.3),
          ),
        ),
      ),
    ),
    KCollectionGrid(
      itemCount: 6,
      mobileMinTileWidth: _mobileMinTile,
      desktopMinTileWidth: _desktopMinTile,
      tileAspect: 0,
      footerExtent: KDotTile.extentOf(scaler),
      spacing: KSpace.x2,
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x2),
      itemBuilder: (_, _) => const KDotTile.skeleton(),
    ),
  ];
}
