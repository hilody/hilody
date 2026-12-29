import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/browse/browse_items.dart';
import '../../../library/domain/search/library_search.dart';
import '../../../library/state/library_search_provider.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/browse/play_actions.dart';
import '../../../library/ui/browse/play_count_bar.dart';
import '../../../library/ui/collections/album_tile.dart';
import '../../../library/ui/collections/artist_tile.dart';
import '../../../library/ui/selection/selection_inset.dart';
import '../../../library/ui/songs/song_list.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../home/ui/home_shelf.dart';

enum SearchKind { all, songs, albums, artists }

/// Song rows on the "all" view.
const _allSongRows = 5;

/// Longest query quoted in "nothing found".
const _quotedRunes = 80;

/// One kind of cards of a query: how many match (null: not known yet), the
/// cards to draw (null: still read) and whether a read failed.
typedef _Cards<T> = ({int? total, List<T>? rows, bool failed});

/// What the screen shows for [query], read from the providers.
class SearchResults {
  SearchResults._(
    this.query,
    this.kind,
    this._songs,
    this._albums,
    this._artists,
  );

  factory SearchResults.watch(
    WidgetRef ref, {
    required String query,
    required SearchKind kind,
  }) {
    final songs = ref.watch(librarySearchSongsProvider(query));
    final ids = songs.value;
    // Every field of an album or an artist is a field of a song too.
    if (ids == null || ids.isEmpty) {
      const none = (total: null, rows: null, failed: false);
      return SearchResults._(query, SearchKind.all, songs, none, none);
    }
    final albums = _watch(
      ref,
      ref.watch(librarySearchAlbumsProvider(query)),
      (limit) => librarySearchAlbumCardsProvider((query: query, limit: limit)),
      all: kind == SearchKind.albums,
    );
    final artists = _watch(
      ref,
      ref.watch(librarySearchArtistsProvider(query)),
      (limit) => librarySearchArtistCardsProvider((query: query, limit: limit)),
      all: kind == SearchKind.artists,
    );
    // The chosen kind lost its last match: back to everything.
    final gone =
        (kind == SearchKind.albums && albums.total == 0) ||
        (kind == SearchKind.artists && artists.total == 0);
    return SearchResults._(
      query,
      gone ? SearchKind.all : kind,
      songs,
      albums,
      artists,
    );
  }

  static _Cards<T> _watch<T>(
    WidgetRef ref,
    AsyncValue<LibraryKeyMatches> matches,
    StreamProvider<List<T>> Function(int limit) cards, {
    required bool all,
  }) {
    final shelf = ref.watch(cards(librarySearchShelfLimit));
    final full = all ? ref.watch(cards(librarySearchCardLimit)) : null;
    final rows = full?.value ?? shelf.value;
    return (
      total: matches.value?.total,
      rows: rows,
      // An error over values already read keeps them.
      failed:
          (!matches.hasValue && matches.hasError) ||
          (rows == null && shelf.hasError) ||
          // Not the 20 of the shelf passed off as the whole grid.
          (full != null && !full.hasValue && full.hasError),
    );
  }

  final String query;
  final SearchKind kind;
  final AsyncValue<List<TrackId>> _songs;
  final _Cards<AlbumSummary> _albums;
  final _Cards<ArtistSummary> _artists;

  /// The filter chips; null without songs.
  Widget? chips(
    BuildContext context, {
    required ValueChanged<SearchKind> onKind,
  }) {
    final ids = _songs.value;
    if (ids == null || ids.isEmpty) return null;
    final l10n = AppLocalizations.of(context);
    KChip chip(SearchKind k, String name, int? count) => KChip(
      label: Text(count == null ? name : '$name $count'),
      selected: kind == k,
      enabled: k == SearchKind.all || (count ?? 0) > 0,
      onTap: () => onKind(k),
    );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: libraryGutter(context),
        vertical: KSpace.x2,
      ),
      child: KChipLine(
        alignStart: true,
        children: [
          chip(SearchKind.all, l10n.searchAll, null),
          chip(SearchKind.songs, l10n.libraryTabSongs, ids.length),
          chip(
            SearchKind.albums,
            l10n.libraryTabAlbums,
            _albums.failed ? null : _albums.total,
          ),
          chip(
            SearchKind.artists,
            l10n.libraryTabArtists,
            _artists.failed ? null : _artists.total,
          ),
        ],
      ),
    );
  }

  /// [onUsed]: a result was played or opened. [top] scrolls above the
  /// results; with it, a query that found nothing shows [top] alone.
  Widget body(
    BuildContext context,
    WidgetRef ref, {
    required ScrollController controller,
    required ValueChanged<SearchKind> onKind,
    required VoidCallback onUsed,
    Widget? top,
  }) {
    final l10n = AppLocalizations.of(context);
    final ids = _songs.value;
    final head = top == null
        ? null
        : Padding(
            padding: EdgeInsets.symmetric(
              horizontal: libraryGutter(context),
              vertical: KSpace.x2,
            ),
            child: top,
          );
    if (ids == null) {
      final failed = Center(
        child: SearchFailedNote(
          message: l10n.searchFailed,
          onRetry: () {
            ref.invalidate(librarySearchSongsProvider(query));
            ref.invalidate(librarySearchAlbumsProvider(query));
            ref.invalidate(librarySearchArtistsProvider(query));
          },
        ),
      );
      return head == null
          ? failed
          : Column(
              children: [
                head,
                Expanded(child: failed),
              ],
            );
    }
    if (ids.isEmpty && head != null) {
      return SingleChildScrollView(controller: controller, child: head);
    }
    if (ids.isEmpty) {
      final quoted = query.characters.length > _quotedRunes
          ? '${query.characters.take(_quotedRunes)}…'
          : query;
      return KEmpty(
        aboveDock: true,
        announce: true,
        icon: KIcons.search,
        title: l10n.searchNoResults(quoted),
        message: l10n.searchNoResultsHint,
      );
    }
    final playContext = PlayContext(
      PlayContextKind.queue,
      label: l10n.navSearch,
    );
    Widget songs({int? limit}) => SongSlivers.ids(
      ids: ids,
      limit: limit,
      playContext: playContext,
      onPlayed: onUsed,
    );
    return CustomScrollView(
      // A new query or kind starts at the top.
      key: ValueKey((query, kind)),
      controller: controller,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (head != null) SliverToBoxAdapter(child: head),
        ...switch (kind) {
          SearchKind.all => [
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
              sliver: SliverToBoxAdapter(
                child: KSeeAllTitle(
                  text: '${l10n.libraryTabSongs} ${ids.length}',
                  onSeeAll: () => onKind(SearchKind.songs),
                  seeAllTooltip: l10n.libraryShelfSeeAll,
                  seeAllLabel: l10n.onlineSeeAllOf(l10n.libraryTabSongs),
                ),
              ),
            ),
            songs(limit: _allSongRows),
            _shelf(
              context,
              l10n,
              _albums,
              name: l10n.libraryTabAlbums,
              failedText: l10n.searchAlbumsFailed,
              cardKind: HomeCardKind.album,
              onSeeAll: () => onKind(SearchKind.albums),
              onRetry: () => _retryAlbums(ref),
              card: (a) => AlbumCard(album: a, onOpened: onUsed),
            ),
            _shelf(
              context,
              l10n,
              _artists,
              name: l10n.libraryTabArtists,
              failedText: l10n.searchArtistsFailed,
              cardKind: HomeCardKind.artist,
              onSeeAll: () => onKind(SearchKind.artists),
              onRetry: () => _retryArtists(ref),
              card: (a) => ArtistCard(artist: a, onOpened: onUsed),
            ),
            const SelectionInsetSliver(),
          ],
          SearchKind.songs => [
            SliverToBoxAdapter(
              child: PlayCountBar(
                label: l10n.librarySongCount(ids.length),
                onPlay: () {
                  onUsed();
                  unawaited(playAll(ref, context, ids, playContext));
                },
                onShuffle: () {
                  onUsed();
                  unawaited(shuffleAll(ref, context, ids, playContext));
                },
              ),
            ),
            songs(),
            const SelectionInsetSliver(),
          ],
          SearchKind.albums => [
            if (_albums.failed)
              SliverToBoxAdapter(
                child: SearchFailedNote(
                  message: l10n.searchAlbumsFailed,
                  onRetry: () => _retryAlbums(ref),
                ),
              )
            else
              AlbumGrid(
                albums: _albums.rows ?? const [],
                onOpened: onUsed,
                padding: EdgeInsets.symmetric(
                  horizontal: libraryGutter(context),
                ),
              ),
            ?_capped(context, _albums, l10n.searchAlbumsCapped),
            const SelectionInsetSliver(),
          ],
          SearchKind.artists => [
            if (_artists.failed)
              SliverToBoxAdapter(
                child: SearchFailedNote(
                  message: l10n.searchArtistsFailed,
                  onRetry: () => _retryArtists(ref),
                ),
              )
            else
              KCollectionGrid(
                itemCount: _artists.rows?.length ?? 0,
                mobileMinTileWidth: 100,
                desktopMinTileWidth: 160,
                footerExtent: KGridCard.footerExtent(
                  MediaQuery.textScalerOf(context),
                ),
                padding: EdgeInsets.symmetric(
                  horizontal: libraryGutter(context),
                ),
                itemBuilder: (context, i) =>
                    ArtistCard(artist: _artists.rows![i], onOpened: onUsed),
              ),
            ?_capped(context, _artists, l10n.searchArtistsCapped),
            const SelectionInsetSliver(),
          ],
        },
      ],
    );
  }

  void _retryAlbums(WidgetRef ref) {
    ref.invalidate(librarySearchAlbumsProvider(query));
    ref.invalidate(librarySearchAlbumCardsProvider);
  }

  void _retryArtists(WidgetRef ref) {
    ref.invalidate(librarySearchArtistsProvider(query));
    ref.invalidate(librarySearchArtistCardsProvider);
  }

  Widget _shelf<T>(
    BuildContext context,
    AppLocalizations l10n,
    _Cards<T> cards, {
    required String name,
    required String failedText,
    required HomeCardKind cardKind,
    required VoidCallback onSeeAll,
    required VoidCallback onRetry,
    required Widget Function(T card) card,
  }) {
    if (cards.failed) {
      return SliverToBoxAdapter(
        child: SearchFailedNote(message: failedText, onRetry: onRetry),
      );
    }
    if (cards.total == 0) return const SliverToBoxAdapter();
    final loading = cards.total == null || cards.rows == null;
    // Desktop: the cards stop where the song rows do, inside the column's
    // gutter. Mobile rows are full width, so the shelf is too.
    final inset = FormFactor.of(context) == FormFactor.desktop
        ? libraryGutter(context)
        : 0.0;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      sliver: SliverToBoxAdapter(
        child: HomeShelf<T>(
          gutter: inset > 0 ? 0 : null,
          title: loading ? name : '$name ${cards.total}',
          kind: cardKind,
          rows: loading ? null : cards.rows,
          loading: loading,
          emptyText: null,
          onSeeAll: loading ? null : onSeeAll,
          card: (context, rows, i) => card(rows[i]),
        ),
      ),
    );
  }

  Widget? _capped<T>(
    BuildContext context,
    _Cards<T> cards,
    String Function(int shown, int total) text,
  ) {
    final total = cards.total ?? 0;
    if (cards.failed || total <= librarySearchCardLimit) return null;
    return SliverPadding(
      padding: const EdgeInsets.all(KSpace.x4),
      sliver: SliverToBoxAdapter(
        child: Text(
          text(librarySearchCardLimit, total),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// [message] and "Try again".
class SearchFailedNote extends StatelessWidget {
  const SearchFailedNote({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(KSpace.x4),
    child: Semantics(
      liveRegion: true,
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: KSpace.x3,
        runSpacing: KSpace.x2,
        children: [
          Icon(KIcons.errorCircle, color: Theme.of(context).colorScheme.error),
          Text(message),
          KErrorAction(
            label: AppLocalizations.of(context).libraryRetry,
            onPressed: onRetry,
          ),
        ],
      ),
    ),
  );
}
