import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../l10n/gen/app_localizations.dart';
import '../../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../../library/ui/browse/library_labels.dart';
import '../../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../../library/ui/selection/selection_inset.dart';
import '../../../../../media/domain/play_context.dart';
import '../../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../detail/detail_hero_actions.dart';
import '../../../source/refresh_keys.dart';
import '../../cloud_kinds.dart';
import '../cloud_menus.dart';
import '../cloud_play.dart';
import '../cloud_song_row.dart';
import 'cloud_detail_hero.dart';

/// Detail page for a cloud library album.
class CloudAlbumPage extends ConsumerWidget {
  const CloudAlbumPage({
    super.key,
    required this.kind,
    required this.accountUid,
    required this.albumId,
    this.cardHint,
  });

  final CloudKind kind;
  final String accountUid;
  final String albumId;
  final CloudAlbumCard? cardHint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final account = resolveCloudAccount(ref, accountUid);
    final accountName = account?.name ?? kind.shortTitle;
    final provider = cloudAlbumDetailProvider((kind: kind.name, id: albumId));
    final asyncDetail = ref.watch(provider);
    Future<void> refresh() => ref.read(provider.notifier).refresh();
    final listKey = 'cloud:album:$accountUid:$albumId';

    return RefreshKeys(
      onRefresh: () => unawaited(refresh()),
      child: CloudDetailShell<CloudAlbumDetail>(
        kind: kind,
        accountUid: accountUid,
        accountName: accountName,
        nameHint: cardHint?.title,
        kindLabel: l10n.onlineKindAlbum,
        circle: false,
        numbered: true,
        asyncResult: asyncDetail,
        isEmpty: (d) => d.songs.isEmpty,
        titleOf: (d) => d.album.title,
        onRefresh: refresh,
        builder: (context, detail) {
          final album = detail.album;
          final songs = detail.songs;
          final durations = [for (final s in songs) cloudSongDuration(s)];
          final allHaveDuration =
              songs.isNotEmpty && durations.every((d) => d != null);
          final totalMs = allHaveDuration
              ? durations.fold<int>(0, (sum, d) => sum + d!.inMilliseconds)
              : 0;
          final line3 = [
            '${l10n.onlineKindAlbum} · $accountName',
            if (album.year != null) '${album.year}',
            l10n.onlineDetailSongCount(album.songCount ?? songs.length),
            if (allHaveDuration) formatTotalDuration(l10n, totalMs),
          ].join(' · ');

          void play({int startIndex = 0, bool shuffle = false}) => unawaited(
            playCloudSongs(
              ProviderScope.containerOf(context, listen: false),
              context,
              accountUid: accountUid,
              listKey: listKey,
              items: songs,
              startIndex: startIndex,
              shuffle: shuffle,
              playContext: PlayContext(
                PlayContextKind.album,
                ref: '$accountUid:$albumId',
                label: album.title,
              ),
            ),
          );

          return KDetailLayout(
            header: CloudDetailHero(
              kind: kind,
              accountUid: accountUid,
              coverRef: album.coverRef,
              placeholderSeed: album.id,
              title: album.title,
              line2: album.artist,
              line3: line3,
              albumTitle: album.title,
              albumArtist: album.artist,
              trackLocators: [for (final s in songs) s.locator],
              actions: DetailHeroActions(
                artist: false,
                canPlay: songs.isNotEmpty,
                onPlay: () => play(),
                onShuffle: () => play(shuffle: true),
                trailing: detailHeroTrailing(
                  context,
                  onAddTo: songs.isEmpty
                      ? null
                      : () => unawaited(
                          openCloudAddToMenu(
                            context,
                            accountUid: accountUid,
                            accountName: accountName,
                            title: album.title,
                            isPlaylist: false,
                            songs: songs,
                          ),
                        ),
                ),
              ),
            ),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: libraryRowGutter(context),
                ),
                sliver: SliverFixedExtentList(
                  itemExtent: KMediaCard.extentOf(
                    MediaQuery.textScalerOf(context),
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => CloudSongRow(
                      key: ValueKey(songs[i].locator),
                      kind: kind,
                      accountUid: accountUid,
                      accountName: accountName,
                      listKey: listKey,
                      song: songs[i],
                      number: i + 1,
                      positionMax: songs.length,
                      showAlbum: false,
                      onPlay: () => play(startIndex: i),
                    ),
                    childCount: songs.length,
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
