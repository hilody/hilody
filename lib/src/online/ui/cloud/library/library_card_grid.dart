import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: only the type CloudAccountView
import '../../../../library/data/cloud/cloud_accounts_query.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../library/ui/covers/source_mark.dart';
import '../../../../library/ui/collections/album_tile.dart'
    show albumCardMaxWidth, albumCardSpacing;
import '../../../../library/ui/selection/selection_inset.dart';
import '../../../domain/contract/online_card.dart' show OnlineCardKind;
import '../../detail/detail_lines.dart' show detailFallbackName;
import '../../rows/online_card_tile.dart' show OnlineCardTile;
import '../../states/near_end_listener.dart';
import '../../states/paged_list_skeleton.dart';
import '../cloud_kinds.dart';
import '../cloud_routes.dart';
import '../page/cloud_page_states.dart';
import 'cloud_cover.dart';
import 'cloud_menus.dart';

/// Filled album card for cloud library grids and search shelves.
class CloudAlbumTile extends StatelessWidget {
  const CloudAlbumTile({
    super.key,
    required this.kind,
    required this.account,
    required this.album,
    this.anyAccount = false,
    this.marked = false,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final CloudAlbumCard album;

  /// The card is outside the page of its account (see [CloudCover.anyAccount]).
  /// It has no ⋮ then: the menu reads the songs of the viewed account only.
  final bool anyAccount;

  /// See [CloudSongRow.marked].
  final bool marked;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final artist = album.artist?.trim() ?? '';
    void openMenu({required bool viaKeyboard}) => unawaited(
      openCloudCardMenu(
        context,
        kind: kind,
        accountUid: account.uid,
        accountName: account.name,
        id: album.id,
        title: album.title,
        subtitle: album.artist,
        coverRef: album.coverRef,
        albumArtist: album.artist,
        artistId: album.artistId,
        year: album.year,
        isPlaylist: false,
        viaKeyboard: viaKeyboard,
      ),
    );
    final card = KGridCard(
      filled: true,
      title: album.title,
      subtitle: artist.isNotEmpty
          ? artist
          : detailFallbackName(
              l10n,
              OnlineCardKind.album,
              kind.shortTitle(context),
            ),
      onTap: () => context.push<void>(
        cloudAlbumPath(kind.name, account.uid, album.id),
        extra: album,
      ),
      menuLabel: anyAccount ? null : l10n.libraryMenuMore,
      onMenu: anyAccount ? null : () => openMenu(viaKeyboard: true),
      semanticsNote: marked ? l10n.libraryRowSourceNote(account.name) : null,
      coverBuilder: (_, side) {
        final cover = CloudCover(
          kind: kind,
          accountUid: account.uid,
          anyAccount: anyAccount,
          coverRef: album.coverRef,
          placeholderSeed: album.id,
          dimension: side,
          radius: KGridCard.filledCoverRadius,
          albumTitle: album.title,
          albumArtist: album.artist,
        );
        if (!marked) return cover;
        return Stack(
          children: [
            cover,
            SourceCornerBadge(
              size: KIconSize.md,
              inset: KSpace.x1,
              builder: (size) => SourceMark.cloud(account.uid, size: size),
            ),
          ],
        );
      },
    );
    if (anyAccount) return card;
    return KContextRegion(
      onOpen: (at) => openMenu(viaKeyboard: at == null),
      child: card,
    );
  }
}

/// Round artist card for cloud library grids and search shelves.
class CloudArtistTile extends StatelessWidget {
  const CloudArtistTile({
    super.key,
    required this.kind,
    required this.account,
    required this.artist,
    this.anyAccount = false,
    this.marked = false,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final CloudArtistCard artist;

  /// See [CloudCover.anyAccount].
  final bool anyAccount;

  /// Line 2 names the account first: a round photo carries no mark.
  final bool marked;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final albumCount = artist.albumCount;
    final subtitle = albumCount == null
        ? detailFallbackName(
            l10n,
            OnlineCardKind.artist,
            kind.shortTitle(context),
          )
        : l10n.libraryAlbumCount(albumCount);
    return KGridCard(
      circle: true,
      title: artist.name,
      // The fallback line may already end with the name.
      subtitle: marked && !subtitle.endsWith(' ${account.name}')
          ? '${account.name} · $subtitle'
          : subtitle,
      onTap: () => context.push<void>(
        cloudArtistPath(kind.name, account.uid, artist.id),
        extra: artist,
      ),
      coverBuilder: (_, side) => CloudCover(
        kind: kind,
        accountUid: account.uid,
        anyAccount: anyAccount,
        coverRef: artist.coverRef,
        placeholderSeed: artist.id,
        dimension: side,
        circle: true,
        placeholderIcon: KIcons.artists,
      ),
    );
  }
}

/// Square playlist card for cloud library grids.
class CloudPlaylistTile extends StatelessWidget {
  const CloudPlaylistTile({
    super.key,
    required this.kind,
    required this.account,
    required this.playlist,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final CloudPlaylistCard playlist;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final count = playlist.songCount;
    final menuSubtitle = count == null
        ? l10n.onlineKindPlaylist
        : l10n.onlineDetailSongCount(count);
    final cardSubtitle = count == null
        ? detailFallbackName(
            l10n,
            OnlineCardKind.playlist,
            kind.shortTitle(context),
          )
        : menuSubtitle;
    void openMenu({required bool viaKeyboard}) => unawaited(
      openCloudCardMenu(
        context,
        kind: kind,
        accountUid: account.uid,
        accountName: account.name,
        id: playlist.id,
        title: playlist.name,
        subtitle: menuSubtitle,
        coverRef: playlist.coverRef,
        isPlaylist: true,
        viaKeyboard: viaKeyboard,
      ),
    );
    return KContextRegion(
      onOpen: (at) => openMenu(viaKeyboard: at == null),
      child: KGridCard(
        title: playlist.name,
        subtitle: cardSubtitle,
        onTap: () => context.push<void>(
          cloudPlaylistPath(kind.name, account.uid, playlist.id),
          extra: playlist,
        ),
        menuLabel: l10n.libraryMenuMore,
        onMenu: () => openMenu(viaKeyboard: true),
        coverBuilder: (_, side) => CloudCover(
          kind: kind,
          accountUid: account.uid,
          coverRef: playlist.coverRef,
          placeholderSeed: playlist.id,
          dimension: side,
          radius: OnlineCardTile.playlistCoverRadius,
          placeholderIcon: KIcons.playlists,
        ),
      ),
    );
  }
}

/// Footer under a paginated cloud list or search results section.
///
/// Shows a compact error notice with retry when loading the next page failed
/// (preserving already-loaded items), or "Đang tải thêm…" while more pages
/// remain.
class CloudPagingFooter extends StatelessWidget {
  const CloudPagingFooter({
    super.key,
    required this.loadingMore,
    required this.hasMore,
    required this.offline,
    required this.error,
    required this.onRetry,
    this.stalled = false,
    this.empty = false,
  });

  final bool loadingMore;
  final bool hasMore;
  final bool offline;
  final SourceError? error;
  final VoidCallback onRetry;

  /// The load stopped at its page limit; [onRetry] reads on.
  final bool stalled;

  /// Nothing is listed yet.
  final bool empty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (offline || error != null) {
      return Padding(
        padding: const EdgeInsets.all(KSpace.x4),
        child: KInlineNotice(
          tone: KInlineNoticeTone.error,
          icon: offline ? KIcons.offlineNetwork : KIcons.warning,
          message: offline ? l10n.cloudOfflineTitle : l10n.onlineNextPageFailed,
          actionLabel: l10n.onlineRetry,
          onAction: onRetry,
        ),
      );
    }
    if (stalled) {
      return Padding(
        padding: const EdgeInsets.all(KSpace.x4),
        child: KInlineNotice(
          icon: KIcons.search,
          message: empty
              ? l10n.cloudPagingStalledEmpty
              : l10n.cloudPagingStalled,
          actionLabel: l10n.cloudPagingReadMore,
          onAction: onRetry,
        ),
      );
    }
    if (!hasMore && !loadingMore) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.all(KSpace.x4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: KSpace.x2,
          children: [
            Icon(
              KIcons.rescan,
              size: KIconSize.sm,
              color: scheme.onSurfaceVariant,
            ),
            Flexible(
              child: Text(
                l10n.onlineLoadingMore,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Paginated card grid for one tab of a cloud library page.
class CloudPagedCardGrid<T> extends StatelessWidget {
  const CloudPagedCardGrid({
    super.key,
    required this.kind,
    required this.account,
    required this.state,
    required this.filledCards,
    required this.emptyIcon,
    required this.emptyMessage,
    required this.itemBuilder,
    required this.onRefresh,
    required this.onLoadMore,
    this.artists = false,
  });

  /// The cards are artists: the first load waits as round ones.
  final bool artists;

  final CloudKind kind;
  final CloudAccountView account;
  final CloudPagedListState<T> state;
  final bool filledCards;
  final IconData emptyIcon;
  final String emptyMessage;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final emptyBusy =
        state.items.isEmpty &&
        !state.hasMore &&
        !state.loading &&
        state.error?.kind == SourceErrorKind.rateLimited;
    final Widget child;
    if (state.loading && state.items.isEmpty) {
      child = PagedListSkeleton(
        grid: true,
        kind: artists
            ? KShelfSkeletonKind.artist
            : filledCards
            ? KShelfSkeletonKind.album
            : KShelfSkeletonKind.playlist,
      );
    } else if (state.items.isEmpty && !state.hasMore) {
      if (state.offline) {
        child = CloudOfflineView(onRetry: () => unawaited(onRefresh()));
      } else if (state.error?.kind == SourceErrorKind.authFailed) {
        child = CloudNeedsLoginView(
          kind: kind,
          accountName: account.name,
          onSignIn: () => openCloudAccountPage(context, kind.name, account.uid),
        );
      } else if (emptyBusy) {
        child = CloudServerBusyView(
          kind: kind,
          accountName: account.name,
          onRefresh: onRefresh,
        );
      } else if (state.error != null) {
        child = CloudUnreachableView(
          kind: kind,
          accountName: account.name,
          onRetry: () => unawaited(onRefresh()),
          error: state.error,
          onSignInAgain: () => signInCloudAccountAgain(context, kind, account),
        );
      } else {
        child = KEmpty(aboveDock: true, icon: emptyIcon, message: emptyMessage);
      }
    } else {
      final isRefreshBusy =
          state.error?.kind == SourceErrorKind.rateLimited &&
          !state.loadMoreFailed;
      final scaler = MediaQuery.textScalerOf(context);
      final footerExtent = KGridCard.footerExtent(scaler, filled: filledCards);
      final grid = RefreshIndicator(
        onRefresh: onRefresh,
        child: NearEndListener(
          stalled: state.stalled,
          onNearEnd: () {
            if (!state.offline && state.error == null) onLoadMore();
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.only(top: KSpace.x2),
                sliver: KCollectionGrid(
                  itemCount: state.items.length,
                  maxTileWidth: albumCardMaxWidth,
                  spacing: albumCardSpacing,
                  footerExtent: footerExtent,
                  padding: EdgeInsets.symmetric(
                    horizontal: libraryGutter(context),
                  ),
                  itemBuilder: (ctx, i) => itemBuilder(ctx, state.items[i]),
                ),
              ),
              SliverToBoxAdapter(
                child: CloudPagingFooter(
                  loadingMore: state.loadingMore,
                  hasMore: state.hasMore && !isRefreshBusy,
                  offline: state.offline,
                  error: isRefreshBusy ? null : state.error,
                  onRetry: onLoadMore,
                  stalled: state.stalled,
                  empty: state.items.isEmpty,
                ),
              ),
              const SelectionInsetSliver(),
            ],
          ),
        ),
      );
      child = isRefreshBusy
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CloudServerBusyNotice(kind: kind, accountName: account.name),
                Expanded(child: grid),
              ],
            )
          : grid;
    }

    return CloudBusyAutoReloader(
      busy: emptyBusy,
      hasContent: state.items.isNotEmpty,
      retryAfter: state.error?.retryAfter,
      scopeKey: account.uid,
      onReload: () => unawaited(onRefresh()),
      child: child,
    );
  }
}
