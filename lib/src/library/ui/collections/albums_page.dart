import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'album_tile.dart';
import '../selection/selection_inset.dart';
import 'collection_parts.dart';

/// The Albums list: a grid of covers or rows, sorted and filtered.
class AlbumsPage extends StatelessWidget {
  const AlbumsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return LibraryListScaffold(
      tab: LibraryTab.albums,
      child: LibraryListFrame(
        list: BrowseList.albums,
        filterHint: l10n.libraryFilterAlbumsHint,
        viewBuilder: (context, input) =>
            CollectionViewSwitch(list: BrowseList.albums, view: input.view),
        builder: (context, input) => (
          leading: _AlbumsLeading(input: input),
          body: _AlbumsBody(input: input),
        ),
      ),
    );
  }
}

CollectionViewKey _key(LibraryListInput input) =>
    (sort: input.sort, filter: input.filter);

class _AlbumsLeading extends ConsumerWidget {
  const _AlbumsLeading({required this.input});

  final LibraryListInput input;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final shown = ref.watch(albumListProvider(_key(input))).value?.length;
    final total = ref.watch(albumSummariesProvider).value?.length;
    return CollectionBarLeading(
      text: collectionCountText(
        shown: shown,
        total: total,
        filtering: input.filter.isNotEmpty,
        plain: l10n.libraryAlbumCount,
        unit: l10n.libraryUnitAlbums,
        l10n: l10n,
      ),
    );
  }
}

class _AlbumsBody extends ConsumerWidget {
  const _AlbumsBody({required this.input});

  final LibraryListInput input;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gutter = libraryGutter(context);
    final sections = ref.watch(albumSectionsProvider(_key(input)));
    final byArtist = input.sort.primary.criterion == SortCriterion.artist;
    return collectionBody(
      context,
      ref.watch(albumListProvider(_key(input))),
      onRetry: () => ref.invalidate(albumSummariesProvider),
      (albums) {
        final grid = input.view == CollectionView.grid;
        return LibraryFastScroll(
          key: ValueKey(input.view),
          targetCount: 1,
          sections: [sections],
          sort: input.sort.primary.criterion,
          total: albums.length,
          unit: LibraryUnit.albums,
          songs: false,
          onTypeAhead: collectionTypeAhead<AlbumSummary>(
            () => albums,
            // The column the list is sorted by: the artist, else the title.
            (a) => sortKeyOf(byArtist ? (a.artist ?? '') : a.title),
          ),
          builder: (context, scroll, targets) => CustomScrollView(
            controller: scroll,
            slivers: [
              if (grid)
                AlbumGrid(
                  albums: albums,
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  fastScrollTarget: targets.single,
                )
              else
                fastScrollRowsSliver(
                  context,
                  target: targets.single,
                  count: albums.length,
                  builder: (context, i) => AlbumTile(album: albums[i]),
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
