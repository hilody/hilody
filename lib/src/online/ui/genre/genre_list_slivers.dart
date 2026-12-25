import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/contract/genre_list.dart';
import '../states/skeleton_title_bar.dart';
import '../search/online_locations.dart';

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
  final textTheme = Theme.of(context).textTheme;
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
        mobileMinTileWidth: 150,
        desktopMinTileWidth: 200,
        tileAspect: 0,
        widenForBigText: false,
        footerExtent: KColorTile.extentOf(scaler, textTheme),
        padding: EdgeInsets.fromLTRB(
          gutter,
          group.title == null ? KSpace.x2 : 0,
          gutter,
          KSpace.x2,
        ),
        itemBuilder: (context, i) {
          final genre = group.genres[i];
          return KColorTile(
            seed: genre.title,
            title: genre.title,
            icon: KIcons.genres,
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
  final textTheme = Theme.of(context).textTheme;
  return [
    SliverToBoxAdapter(
      child: Semantics(
        container: true,
        label: label,
        child: ExcludeSemantics(
          child: Padding(
            padding: EdgeInsets.fromLTRB(gutter, KSpace.x2, gutter, KSpace.x2),
            child: const SkeletonTitleBar(fontSize: 14),
          ),
        ),
      ),
    ),
    KCollectionGrid(
      itemCount: 6,
      mobileMinTileWidth: 150,
      desktopMinTileWidth: 200,
      tileAspect: 0,
      widenForBigText: false,
      footerExtent: KColorTile.extentOf(scaler, textTheme),
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x2),
      itemBuilder: (_, _) => const KColorTile.skeleton(),
    ),
  ];
}
