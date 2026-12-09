import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/browse/browse_items.dart';
import '../../../../library/state/home/home_see_all_list.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../library/ui/collections/album_tile.dart';
import '../../../../library/ui/collections/artist_tile.dart';
import '../../../../library/ui/detail/detail_header.dart';
import '../../home_locations.dart';
import 'home_see_all_body.dart';

/// A see-all page of cards: header with back and the shelf's title, and the
/// cards of [provider] in a grid, loaded a page at a time while it scrolls.
/// [grid] draws the loaded rows as one sliver.
class HomeGridPage<T> extends ConsumerWidget {
  const HomeGridPage({
    super.key,
    required this.title,
    required this.provider,
    required this.emptyIcon,
    required this.emptyText,
    required this.grid,
  });

  final String title;
  final NotifierProvider<HomeSeeAllList<String, T>, HomeSeeAllState<String, T>>
  provider;
  final IconData emptyIcon;
  final String emptyText;
  final Widget Function(BuildContext context, List<T> rows, EdgeInsets padding)
  grid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.read(provider.notifier);
    return DetailFrame(
      title: title,
      titleInContent: false,
      fallback: HomeLocations.root,
      child: HomeSeeAllBody<String, T>(
        state: ref.watch(provider),
        onRetry: list.retry,
        onLoadNext: list.loadNext,
        emptyIcon: emptyIcon,
        emptyText: emptyText,
        rows: (context, rows) => [
          grid(
            context,
            rows,
            EdgeInsets.symmetric(horizontal: libraryGutter(context)),
          ),
        ],
      ),
    );
  }
}

/// Album gần đây: library albums by their newest play, as the Albums grid.
class HomeAlbumsPage extends StatelessWidget {
  const HomeAlbumsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return HomeGridPage<AlbumSummary>(
      title: l10n.homeShelfAlbums,
      provider: homeSeeAllAlbumsProvider,
      emptyIcon: KIcons.albums,
      emptyText: l10n.homeAlbumsEmpty,
      grid: (context, rows, padding) =>
          AlbumGrid(albums: rows, padding: padding),
    );
  }
}

/// Nghệ sĩ gần đây: library artists by their newest play, as the Artists
/// grid (100 dp tiles on mobile, 160 on desktop). Cards only: the summaries
/// the Home reads give carry no album count or length, which a row would show.
class HomeArtistsPage extends StatelessWidget {
  const HomeArtistsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return HomeGridPage<ArtistSummary>(
      title: l10n.homeShelfArtists,
      provider: homeSeeAllArtistsProvider,
      emptyIcon: KIcons.artists,
      emptyText: l10n.homeArtistsEmpty,
      grid: (context, rows, padding) => KCollectionGrid(
        itemCount: rows.length,
        mobileMinTileWidth: 100,
        desktopMinTileWidth: 160,
        footerExtent: KGridCard.footerExtent(MediaQuery.textScalerOf(context)),
        padding: padding,
        itemBuilder: (context, i) => ArtistCard(artist: rows[i]),
      ),
    );
  }
}
