import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../l10n/gen/app_localizations.dart';
import '../../../../../library/domain/cloud/browse/browse_result.dart';
import '../../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../../library/ui/browse/library_labels.dart';
import '../../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../../library/ui/selection/selection_inset.dart';
import '../../../../../media/domain/play_context.dart';
import '../../../detail/detail_hero_actions.dart';
import '../../../source/refresh_keys.dart';
import '../../cloud_kinds.dart';
import '../../cloud_routes.dart';
import '../cloud_cover.dart';
import '../cloud_menus.dart';
import '../cloud_play.dart';
import '../cloud_saved_actions.dart';
import '../cloud_song_row.dart';
import 'cloud_detail_hero.dart';

final _log = Logger('cloud.album_page');

/// Detail page for a cloud library album.
class CloudAlbumPage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return CloudDetailAccountGate(
      kind: kind,
      accountUid: accountUid,
      nameHint: cardHint?.title,
      kindLabel: l10n.onlineKindAlbum,
      circle: false,
      numbered: true,
      builder: (_, account) => _CloudAlbumBody(
        kind: kind,
        account: account,
        albumId: albumId,
        cardHint: cardHint,
      ),
    );
  }
}

class _CloudAlbumBody extends ConsumerStatefulWidget {
  const _CloudAlbumBody({
    required this.kind,
    required this.account,
    required this.albumId,
    this.cardHint,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final String albumId;
  final CloudAlbumCard? cardHint;

  @override
  ConsumerState<_CloudAlbumBody> createState() => _CloudAlbumBodyState();
}

class _CloudAlbumBodyState extends ConsumerState<_CloudAlbumBody> {
  final _refresher = CloudSavedDetailRefresher();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kind = widget.kind;
    final account = widget.account;
    final albumId = widget.albumId;
    final accountUid = account.uid;
    final accountName = account.name;
    _refresher.trackVisit(kind, accountUid, albumId);
    final provider = cloudAlbumDetailProvider((kind: kind.name, id: albumId));
    final asyncDetail = ref.watch(provider);
    if (!asyncDetail.isLoading) {
      if (asyncDetail.value case BrowseItems<CloudAlbumDetail>(:final value)) {
        final controller = ref.read(provider.notifier);
        final bgToken = controller.backgroundRefreshToken;
        _refresher.maybeRefresh(
          context,
          isMounted: () => mounted,
          detail: value,
          kind: kind,
          accountUid: accountUid,
          remoteId: albumId,
          responseAccountUid: value.album.accountUid,
          responseId: value.album.id,
          isPlaylist: false,
          title: value.album.title,
          artistLine: value.album.artist?.trim() ?? '',
          year: value.album.year,
          declaredSongCount: value.album.songCount,
          songs: value.songs,
          fromCache: controller.servedFromCache,
          shouldRefreshCache: bgToken != null,
          onRefreshStale: () =>
              controller.refreshInBackground(expectedToken: bgToken),
          log: _log,
        );
      }
    }
    Future<void> refresh() => ref.read(provider.notifier).refresh();
    final listKey = 'cloud:album:$accountUid:$albumId';

    return RefreshKeys(
      onRefresh: () => unawaited(refresh()),
      child: CloudDetailShell<CloudAlbumDetail>(
        kind: kind,
        accountUid: accountUid,
        accountName: accountName,
        nameHint: widget.cardHint?.title,
        kindLabel: l10n.onlineKindAlbum,
        circle: false,
        numbered: true,
        asyncResult: asyncDetail,
        accountUidOf: (d) => d.album.accountUid,
        isEmpty: (d) => d.songs.isEmpty,
        titleOf: (d) => d.album.title,
        tintOf: (d) => watchCloudDetailTint(
          context,
          ref,
          kind: kind,
          accountUid: accountUid,
          coverRef: d.album.coverRef,
          albumTitle: d.album.title,
          albumArtist: d.album.artist,
          trackLocators: [for (final s in d.songs) s.locator],
        ),
        onRefresh: refresh,
        builder: (context, detail) {
          final album = detail.album;
          final songs = detail.songs;
          final artistId = album.artistId?.trim();
          final artistName = album.artist?.trim();
          final canOpenArtist =
              artistId != null &&
              artistId.isNotEmpty &&
              artistName != null &&
              artistName.isNotEmpty;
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

          void play({int? startIndex, bool shuffle = false}) => unawaited(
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
              line2AvatarSeed: canOpenArtist ? artistId : null,
              onLine2Tap: canOpenArtist
                  ? () => unawaited(
                      context.push<void>(
                        cloudArtistPath(kind.name, accountUid, artistId),
                        extra: CloudArtistCard(
                          accountUid: accountUid,
                          id: artistId,
                          name: artistName,
                        ),
                      ),
                    )
                  : null,
              line3: line3,
              albumTitle: album.title,
              albumArtist: album.artist,
              trackLocators: [for (final s in songs) s.locator],
              actions: DetailHeroActions(
                artist: false,
                canPlay: songs.isNotEmpty,
                onPlay: () => play(),
                onShuffle: () => play(shuffle: true),
                onMenu: songs.isEmpty
                    ? null
                    : (context, {required viaKeyboard}) => unawaited(
                        openCloudPageMenu(
                          context,
                          kind: kind,
                          accountUid: accountUid,
                          accountName: accountName,
                          remoteId: album.id == albumId ? albumId : null,
                          title: album.title,
                          artistLine: album.artist,
                          year: album.year,
                          songCount: album.songCount,
                          isPlaylist: false,
                          loadSongs: ({onFailed}) async => songs,
                          onPlay: () {
                            if (context.mounted) play();
                          },
                          onShuffle: () {
                            if (context.mounted) play(shuffle: true);
                          },
                          albumArtist: album.artist,
                          artistId: album.artistId,
                          coverRef: album.coverRef,
                          viaKeyboard: viaKeyboard,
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
                      ownAlbumId: albumId,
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
