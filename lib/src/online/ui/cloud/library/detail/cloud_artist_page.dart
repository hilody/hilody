import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../l10n/gen/app_localizations.dart';
import '../../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../../library/ui/collections/album_tile.dart'
    show albumCardMaxWidth, albumCardSpacing;
import '../../../../../library/ui/selection/selection_inset.dart';
import '../../../../../media/domain/play_context.dart';
import '../../../detail/detail_hero_actions.dart';
import '../../../menus/online_page_cancel.dart' show pageRouteOf;
import '../../../rows/online_section.dart' show sectionTitleSliver;
import '../../../source/refresh_keys.dart';
import '../../../source/tab_play_bar.dart';
import '../../cloud_kinds.dart';
import '../../cloud_routes.dart';
import '../cloud_cover.dart';
import '../cloud_menus.dart';
import '../cloud_play.dart';
import '../cloud_song_row.dart';
import '../library_card_grid.dart';
import 'cloud_detail_hero.dart';

const _maxArtistTopSongs = 5;

/// Detail page for a cloud library artist showing hero actions, optional top
/// songs, and albums.
class CloudArtistPage extends StatelessWidget {
  const CloudArtistPage({
    super.key,
    required this.kind,
    required this.accountUid,
    required this.artistId,
    this.cardHint,
  });

  final CloudKind kind;
  final String accountUid;
  final String artistId;
  final CloudArtistCard? cardHint;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return CloudDetailAccountGate(
      kind: kind,
      accountUid: accountUid,
      nameHint: cardHint?.name,
      kindLabel: l10n.onlineKindArtist,
      circle: true,
      numbered: false,
      builder: (_, account) => _CloudArtistBody(
        kind: kind,
        account: account,
        artistId: artistId,
        cardHint: cardHint,
      ),
    );
  }
}

class _CloudArtistBody extends ConsumerStatefulWidget {
  const _CloudArtistBody({
    required this.kind,
    required this.account,
    required this.artistId,
    this.cardHint,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final String artistId;
  final CloudArtistCard? cardHint;

  @override
  ConsumerState<_CloudArtistBody> createState() => _CloudArtistBodyState();
}

class _CloudArtistBodyState extends ConsumerState<_CloudArtistBody> {
  CancelToken? _actionCancel;

  @override
  void dispose() {
    _actionCancel?.cancel();
    super.dispose();
  }

  CancelToken _nextActionCancel() {
    _actionCancel?.cancel();
    final token = CancelToken();
    _actionCancel = token;
    final route = pageRouteOf(context);
    if (route != null && !route.isFirst) {
      unawaited(route.popped.then((_) => token.cancel()));
    }
    return token;
  }

  Future<void> _playArtist({
    required CloudArtistDetail detail,
    required String listKey,
    required PlayContext playContext,
    required bool shuffle,
  }) async {
    final cancel = _nextActionCancel();
    final container = ProviderScope.containerOf(context, listen: false);
    final songs = await loadCloudArtistSongs(
      container,
      context,
      kind: widget.kind,
      accountUid: widget.account.uid,
      accountName: widget.account.name,
      detail: detail,
      cancel: cancel,
    );
    if (songs == null || cancel.isCancelled || !mounted) return;
    await playCloudSongs(
      container,
      context,
      accountUid: widget.account.uid,
      listKey: listKey,
      items: songs,
      shuffle: shuffle,
      playContext: playContext,
    );
  }

  /// The songs of every album, for a ⋮ row; null once the page is left. It has
  /// its own cancel token: a tap on Shuffle must not stop a save silently.
  Future<List<CloudSongItem>?> _menuSongs(
    CloudArtistDetail detail, {
    VoidCallback? onFailed,
  }) async {
    if (!mounted) return null;
    final songs = await loadCloudArtistSongs(
      ProviderScope.containerOf(context, listen: false),
      context,
      kind: widget.kind,
      accountUid: widget.account.uid,
      accountName: widget.account.name,
      detail: detail,
      preferTopSongs: false,
      onFailed: onFailed,
    );
    return mounted ? songs : null;
  }

  Future<void> _openMenu(
    CloudArtistDetail detail, {
    required VoidCallback onShuffle,
    required bool viaKeyboard,
  }) => openCloudPageMenu(
    context,
    kind: widget.kind,
    isArtist: true,
    coverRef: detail.artist.coverRef,
    viaKeyboard: viaKeyboard,
    accountUid: widget.account.uid,
    accountName: widget.account.name,
    title: detail.artist.name,
    isPlaylist: false,
    loadSongs: ({onFailed}) => _menuSongs(detail, onFailed: onFailed),
    onShuffle: onShuffle,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kind = widget.kind;
    final account = widget.account;
    final artistId = widget.artistId;
    final accountUid = account.uid;
    final accountName = account.name;
    final provider = cloudArtistDetailProvider((kind: kind.name, id: artistId));
    final asyncDetail = ref.watch(provider);
    Future<void> refresh() => ref.read(provider.notifier).refresh();
    final listKey = 'cloud:artist:$accountUid:$artistId';

    return RefreshKeys(
      onRefresh: () => unawaited(refresh()),
      child: CloudDetailShell<CloudArtistDetail>(
        kind: kind,
        accountUid: accountUid,
        accountName: accountName,
        nameHint: widget.cardHint?.name,
        kindLabel: l10n.onlineKindArtist,
        circle: true,
        numbered: false,
        asyncResult: asyncDetail,
        accountUidOf: (d) => d.artist.accountUid,
        isEmpty: (d) => d.albums.isEmpty && d.topSongs.isEmpty,
        titleOf: (d) => d.artist.name,
        tintOf: (d) => watchCloudDetailTint(
          context,
          ref,
          kind: kind,
          accountUid: accountUid,
          coverRef: d.artist.coverRef,
          circle: true,
        ),
        onRefresh: refresh,
        builder: (context, detail) {
          final artist = detail.artist;
          final albums = detail.albums;
          final topSongs = detail.topSongs;
          final visibleTopSongs = topSongs.take(_maxArtistTopSongs).toList();
          final canPlay = topSongs.isNotEmpty || albums.isNotEmpty;
          final gutter = libraryGutter(context);
          final scaler = MediaQuery.textScalerOf(context);
          final playContext = PlayContext(
            PlayContextKind.artist,
            ref: '$accountUid:$artistId',
            label: artist.name,
          );

          void playTopSong(int index) => unawaited(
            playCloudSongs(
              ProviderScope.containerOf(context, listen: false),
              context,
              accountUid: accountUid,
              listKey: listKey,
              items: topSongs,
              startIndex: index,
              playContext: playContext,
            ),
          );

          void shuffle() {
            if (!mounted) return;
            unawaited(
              _playArtist(
                detail: detail,
                listKey: listKey,
                playContext: playContext,
                shuffle: true,
              ),
            );
          }

          return KDetailLayout(
            header: CloudDetailHero(
              kind: kind,
              accountUid: accountUid,
              coverRef: artist.coverRef,
              placeholderSeed: artist.id,
              title: artist.name,
              line2: l10n.libraryAlbumCount(artist.albumCount ?? albums.length),
              line3: '${l10n.onlineKindArtist} · $accountName',
              circle: true,
              placeholderIcon: KIcons.artists,
              actions: DetailHeroActions(
                artist: true,
                canPlay: canPlay,
                onPlay: () => unawaited(
                  _playArtist(
                    detail: detail,
                    listKey: listKey,
                    playContext: playContext,
                    shuffle: false,
                  ),
                ),
                onShuffle: shuffle,
                onMenu: canPlay
                    ? (_, {required viaKeyboard}) => unawaited(
                        _openMenu(
                          detail,
                          onShuffle: shuffle,
                          viaKeyboard: viaKeyboard,
                        ),
                      )
                    : null,
              ),
            ),
            slivers: [
              if (visibleTopSongs.isNotEmpty) ...[
                sectionTitleSliver(
                  l10n.onlineTopSongsTitle,
                  gutter,
                  onSeeAll: topSongs.length > _maxArtistTopSongs
                      ? () => unawaited(
                          context.push<void>(
                            cloudArtistTopSongsPath(
                              kind.name,
                              accountUid,
                              artistId,
                            ),
                            extra: artist,
                          ),
                        )
                      : null,
                ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(
                    horizontal: libraryRowGutter(context),
                  ),
                  sliver: SliverFixedExtentList(
                    itemExtent: KMediaCard.extentOf(scaler),
                    delegate: SliverChildBuilderDelegate(
                      (_, i) => CloudSongRow(
                        key: ValueKey(visibleTopSongs[i].locator),
                        kind: kind,
                        accountUid: accountUid,
                        accountName: accountName,
                        listKey: listKey,
                        song: visibleTopSongs[i],
                        showAlbum: true,
                        ownArtistId: artistId,
                        onPlay: () => playTopSong(i),
                      ),
                      childCount: visibleTopSongs.length,
                    ),
                  ),
                ),
              ],
              if (albums.isNotEmpty) ...[
                sectionTitleSliver(l10n.libraryTabAlbums, gutter),
                SliverPadding(
                  padding: const EdgeInsets.only(top: KSpace.x2),
                  sliver: KCollectionGrid(
                    itemCount: albums.length,
                    maxTileWidth: albumCardMaxWidth,
                    spacing: albumCardSpacing,
                    footerExtent: KGridCard.footerExtent(scaler, filled: true),
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    itemBuilder: (_, i) => CloudAlbumTile(
                      kind: kind,
                      account: account,
                      album: albums[i],
                    ),
                  ),
                ),
              ],
              const SelectionInsetSliver(),
            ],
          );
        },
      ),
    );
  }
}

/// See-all page for a cloud artist's top songs, opened from the `›` button on
/// the artist detail page's "Bài nổi bật" heading when more than 5 songs exist.
class CloudArtistTopSongsPage extends StatelessWidget {
  const CloudArtistTopSongsPage({
    super.key,
    required this.kind,
    required this.accountUid,
    required this.artistId,
    this.cardHint,
  });

  final CloudKind kind;
  final String accountUid;
  final String artistId;
  final CloudArtistCard? cardHint;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return CloudDetailAccountGate(
      kind: kind,
      accountUid: accountUid,
      nameHint: l10n.onlineTopSongsTitle,
      kindLabel: l10n.onlineKindArtist,
      circle: false,
      numbered: false,
      builder: (_, account) => _CloudArtistTopSongsBody(
        kind: kind,
        account: account,
        artistId: artistId,
      ),
    );
  }
}

class _CloudArtistTopSongsBody extends ConsumerWidget {
  const _CloudArtistTopSongsBody({
    required this.kind,
    required this.account,
    required this.artistId,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final String artistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final accountUid = account.uid;
    final accountName = account.name;
    final provider = cloudArtistDetailProvider((kind: kind.name, id: artistId));
    final asyncDetail = ref.watch(provider);
    Future<void> refresh() => ref.read(provider.notifier).refresh();
    final listKey = 'cloud:artist:$accountUid:$artistId';

    return RefreshKeys(
      onRefresh: () => unawaited(refresh()),
      child: CloudDetailShell<CloudArtistDetail>(
        kind: kind,
        accountUid: accountUid,
        accountName: accountName,
        nameHint: l10n.onlineTopSongsTitle,
        kindLabel: l10n.onlineKindArtist,
        circle: false,
        numbered: false,
        titleInContent: false,
        asyncResult: asyncDetail,
        accountUidOf: (d) => d.artist.accountUid,
        isEmpty: (d) => d.topSongs.isEmpty,
        titleOf: (_) => l10n.onlineTopSongsTitle,
        onRefresh: refresh,
        builder: (context, detail) {
          final songs = detail.topSongs;
          final scaler = MediaQuery.textScalerOf(context);
          final scheme = Theme.of(context).colorScheme;
          final playContext = PlayContext(
            PlayContextKind.artist,
            ref: '$accountUid:$artistId',
            label: detail.artist.name,
          );
          void play({int? startIndex, bool shuffle = false}) => unawaited(
            playCloudSongs(
              ProviderScope.containerOf(context, listen: false),
              context,
              accountUid: accountUid,
              listKey: listKey,
              items: songs,
              startIndex: startIndex,
              shuffle: shuffle,
              playContext: playContext,
            ),
          );
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: TabPlayBar(
                  count: songs.length,
                  more: false,
                  onPlay: () => play(),
                  onShuffle: () => play(shuffle: true),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: libraryRowGutter(context),
                ),
                sliver: SliverFixedExtentList(
                  itemExtent: KMediaCard.extentOf(scaler),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => CloudSongRow(
                      key: ValueKey(songs[i].locator),
                      kind: kind,
                      accountUid: accountUid,
                      accountName: accountName,
                      listKey: listKey,
                      song: songs[i],
                      showAlbum: true,
                      ownArtistId: artistId,
                      onPlay: () => play(startIndex: i),
                    ),
                    childCount: songs.length,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(KSpace.x4),
                  child: Text(
                    l10n.onlineEndOfList,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ),
              const SelectionInsetSliver(),
            ],
          );
        },
      ),
    );
  }
}
