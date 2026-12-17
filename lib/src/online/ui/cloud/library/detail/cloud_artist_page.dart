import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import '../../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../detail/detail_hero_actions.dart';
import '../../../rows/online_section.dart' show sectionTitleSliver;
import '../../../source/refresh_keys.dart';
import '../../cloud_kinds.dart';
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

class _CloudArtistBody extends ConsumerWidget {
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
        nameHint: cardHint?.name,
        kindLabel: l10n.onlineKindArtist,
        circle: true,
        numbered: false,
        asyncResult: asyncDetail,
        isEmpty: (d) => d.albums.isEmpty && d.topSongs.isEmpty,
        titleOf: (d) => d.artist.name,
        tintOf: (d) => watchCloudDetailTint(
          ref,
          kind: kind,
          accountUid: accountUid,
          coverRef: d.artist.coverRef,
          trackLocators: [for (final s in d.topSongs) s.locator],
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

          Future<void> playArtist({required bool shuffle}) async {
            final container = ProviderScope.containerOf(context, listen: false);
            final songs = await loadCloudArtistSongs(
              container,
              context,
              kind: kind,
              accountUid: accountUid,
              accountName: accountName,
              detail: detail,
            );
            if (songs == null || !context.mounted) return;
            await playCloudSongs(
              container,
              context,
              accountUid: accountUid,
              listKey: listKey,
              items: songs,
              shuffle: shuffle,
              playContext: playContext,
            );
          }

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

          Future<void> openAddTo() async {
            final container = ProviderScope.containerOf(context, listen: false);
            final songs = topSongs.isNotEmpty
                ? topSongs
                : await loadCloudArtistSongs(
                    container,
                    context,
                    kind: kind,
                    accountUid: accountUid,
                    accountName: accountName,
                    detail: detail,
                  );
            if (songs == null || !context.mounted) return;
            await openCloudAddToMenu(
              context,
              accountUid: accountUid,
              accountName: accountName,
              title: artist.name,
              isPlaylist: false,
              songs: songs,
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
              trackLocators: [for (final s in topSongs) s.locator],
              actions: DetailHeroActions(
                artist: false,
                canPlay: canPlay,
                onPlay: () => unawaited(playArtist(shuffle: false)),
                onShuffle: () => unawaited(playArtist(shuffle: true)),
                trailing: detailHeroTrailing(
                  context,
                  onAddTo: canPlay ? () => unawaited(openAddTo()) : null,
                ),
              ),
            ),
            slivers: [
              if (visibleTopSongs.isNotEmpty) ...[
                sectionTitleSliver(l10n.onlineTopSongsTitle, gutter),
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
