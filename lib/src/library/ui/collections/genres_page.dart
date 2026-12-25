import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/list_view_prefs.dart';
import '../../domain/library_tabs.dart';
import '../../state/browse/collection_providers.dart';
import '../../state/browse/section_providers.dart';
import '../browse/fast_scroll_wiring.dart';
import '../browse/library_fast_scroll.dart';
import '../browse/library_list_frame.dart';
import '../browse/library_list_scaffold.dart';
import '../browse/library_navigation.dart';
import '../library_locations.dart';
import '../menus/open_menu.dart';
import '../selection/selection_inset.dart';
import 'collection_parts.dart';
import 'genre_tile.dart';

/// The Genres list: coloured tiles (grid) or rows with the genre name and its
/// song count.
class GenresPage extends StatelessWidget {
  const GenresPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return LibraryListScaffold(
      tab: LibraryTab.genres,
      child: LibraryListFrame(
        list: BrowseList.genres,
        filterHint: l10n.libraryFilterGenresHint,
        viewBuilder: (context, input) =>
            CollectionViewSwitch(list: BrowseList.genres, view: input.view),
        builder: (context, input) => (
          leading: _GenresLeading(input: input),
          body: _GenresBody(input: input),
        ),
      ),
    );
  }
}

CollectionViewKey _key(LibraryListInput input) =>
    (sort: input.sort, filter: input.filter);

class _GenresLeading extends ConsumerWidget {
  const _GenresLeading({required this.input});

  final LibraryListInput input;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final shown = ref.watch(genreListProvider(_key(input))).value?.length;
    final total = ref.watch(genreSummariesProvider).value?.length;
    return CollectionBarLeading(
      text: collectionCountText(
        shown: shown,
        total: total,
        filtering: input.filter.isNotEmpty,
        plain: l10n.libraryGenreCount,
        unit: l10n.libraryUnitGenres,
        l10n: l10n,
      ),
    );
  }
}

class _GenresBody extends ConsumerWidget {
  const _GenresBody({required this.input});

  final LibraryListInput input;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gutter = libraryGutter(context);
    final scaler = MediaQuery.textScalerOf(context);
    final sections = ref.watch(genreSectionsProvider(_key(input)));
    return collectionBody(
      context,
      ref.watch(genreListProvider(_key(input))),
      onRetry: () => ref.invalidate(genreSummariesProvider),
      (genres) {
        final grid = input.view == CollectionView.grid;
        return LibraryFastScroll(
          key: ValueKey(input.view),
          targetCount: 1,
          sections: [sections],
          sort: input.sort.primary.criterion,
          total: genres.length,
          unit: LibraryUnit.genres,
          songs: false,
          onTypeAhead: collectionTypeAhead<GenreSummary>(
            () => genres,
            (g) => sortKeyOf(g.name),
          ),
          builder: (context, scroll, targets) => CustomScrollView(
            controller: scroll,
            slivers: [
              if (grid)
                fastScrollGrid(
                  target: targets.single,
                  itemCount: genres.length,
                  mobileMinTileWidth: 150,
                  desktopMinTileWidth: 200,
                  tileAspect: 0,
                  widenForBigText: false,
                  footerExtent: KColorTile.extentOf(
                    scaler,
                    Theme.of(context).textTheme,
                  ),
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  itemBuilder: (context, i) => _GenreCard(genre: genres[i]),
                )
              else
                fastScrollRowsSliver(
                  context,
                  target: targets.single,
                  count: genres.length,
                  builder: (context, i) => GenreTile(genre: genres[i]),
                ),
              const SelectionInsetSliver(),
            ],
          ),
        );
      },
      skeletonRows: input.view == CollectionView.list,
      roundCover: false,
    );
  }
}

/// Genre tile of the grid.
class _GenreCard extends StatelessWidget {
  const _GenreCard({required this.genre});

  final GenreSummary genre;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    void menu({bool viaKeyboard = false}) => openGenreMenu(
      context,
      genreKey: genre.key,
      name: genre.name,
      viaKeyboard: viaKeyboard,
    );
    return KContextRegion(
      onOpen: (at) => menu(viaKeyboard: at == null),
      child: KColorTile(
        seed: genre.name,
        title: genre.name,
        subtitle: l10n.librarySongCount(genre.trackCount),
        icon: KIcons.genres,
        onTap: () =>
            openLibraryPage(context, LibraryLocations.genre(genre.key)),
        menuLabel: l10n.libraryMenuMore,
        onMenu: () => menu(viaKeyboard: true),
      ),
    );
  }
}
