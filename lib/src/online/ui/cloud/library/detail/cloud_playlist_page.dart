import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../l10n/gen/app_localizations.dart';
import '../../../../../library/domain/cloud/browse/browse_result.dart';
import '../../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../../library/ui/selection/selection_inset.dart';
import '../../../../../media/domain/play_context.dart';
import '../../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../detail/detail_hero_actions.dart';
import '../../../source/refresh_keys.dart';
import '../../cloud_kinds.dart';
import '../cloud_cover.dart';
import '../cloud_menus.dart';
import '../cloud_play.dart';
import '../cloud_saved_actions.dart';
import '../cloud_song_row.dart';
import 'cloud_detail_hero.dart';

final _log = Logger('cloud.playlist_page');

/// Detail page for a cloud library playlist.
class CloudPlaylistPage extends StatelessWidget {
  const CloudPlaylistPage({
    super.key,
    required this.kind,
    required this.accountUid,
    required this.playlistId,
    this.cardHint,
  });

  final CloudKind kind;
  final String accountUid;
  final String playlistId;
  final CloudPlaylistCard? cardHint;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return CloudDetailAccountGate(
      kind: kind,
      accountUid: accountUid,
      nameHint: cardHint?.name,
      kindLabel: l10n.onlineKindPlaylist,
      circle: false,
      numbered: true,
      builder: (_, account) => _CloudPlaylistBody(
        kind: kind,
        account: account,
        playlistId: playlistId,
        cardHint: cardHint,
      ),
    );
  }
}

class _CloudPlaylistBody extends ConsumerStatefulWidget {
  const _CloudPlaylistBody({
    required this.kind,
    required this.account,
    required this.playlistId,
    this.cardHint,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final String playlistId;
  final CloudPlaylistCard? cardHint;

  @override
  ConsumerState<_CloudPlaylistBody> createState() => _CloudPlaylistBodyState();
}

class _CloudPlaylistBodyState extends ConsumerState<_CloudPlaylistBody> {
  static const _maxRefreshesPerVisit = 2;

  (CloudKind, String, String)? _trackedKey;
  int _refreshCount = 0;
  CloudPlaylistDetail? _lastRefreshedDetail;

  void _maybeRefresh(CloudPlaylistDetail detail) {
    if (widget.kind != CloudKind.subsonic) return;
    if (detail.playlist.accountUid != widget.account.uid) return;
    if (detail.songs.isEmpty) return;
    if (_refreshCount >= _maxRefreshesPerVisit) return;
    if (identical(_lastRefreshedDetail, detail)) return;
    _refreshCount++;
    _lastRefreshedDetail = detail;
    final container = ProviderScope.containerOf(context, listen: false);
    unawaited(
      Future<void>.microtask(() async {
        if (!mounted) return;
        await refreshCloudSavedCollection(
          container,
          kind: widget.kind,
          accountUid: widget.account.uid,
          remoteId: widget.playlistId,
          isPlaylist: true,
          title: detail.playlist.name,
          artistLine: '',
          declaredSongCount: detail.playlist.songCount,
          songs: detail.songs,
          log: _log,
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kind = widget.kind;
    final account = widget.account;
    final playlistId = widget.playlistId;
    final accountUid = account.uid;
    final accountName = account.name;
    final visitKey = (kind, accountUid, playlistId);
    if (_trackedKey != visitKey) {
      _trackedKey = visitKey;
      _refreshCount = 0;
      _lastRefreshedDetail = null;
    }
    final provider = cloudPlaylistDetailProvider((
      kind: kind.name,
      id: playlistId,
    ));
    final asyncDetail = ref.watch(provider);
    if (asyncDetail.value case BrowseItems<CloudPlaylistDetail>(:final value)) {
      _maybeRefresh(value);
    }
    Future<void> refresh() => ref.read(provider.notifier).refresh();
    final listKey = 'cloud:playlist:$accountUid:$playlistId';

    return RefreshKeys(
      onRefresh: () => unawaited(refresh()),
      child: CloudDetailShell<CloudPlaylistDetail>(
        kind: kind,
        accountUid: accountUid,
        accountName: accountName,
        nameHint: widget.cardHint?.name,
        kindLabel: l10n.onlineKindPlaylist,
        circle: false,
        numbered: true,
        asyncResult: asyncDetail,
        accountUidOf: (d) => d.playlist.accountUid,
        isEmpty: (d) => d.songs.isEmpty,
        titleOf: (d) => d.playlist.name,
        tintOf: (d) => watchCloudDetailTint(
          context,
          ref,
          kind: kind,
          accountUid: accountUid,
          coverRef: d.playlist.coverRef,
          trackLocators: [for (final s in d.songs) s.locator],
        ),
        onRefresh: refresh,
        builder: (context, detail) {
          final playlist = detail.playlist;
          final songs = detail.songs;
          final line3 = [
            '${l10n.onlineKindPlaylist} · $accountName',
            l10n.onlineDetailSongCount(playlist.songCount ?? songs.length),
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
                PlayContextKind.playlist,
                ref: '$accountUid:$playlistId',
                label: playlist.name,
              ),
            ),
          );

          return KDetailLayout(
            header: CloudDetailHero(
              kind: kind,
              accountUid: accountUid,
              coverRef: playlist.coverRef,
              placeholderSeed: playlist.id,
              title: playlist.name,
              line3: line3,
              placeholderIcon: KIcons.playlists,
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
                            kind: kind,
                            accountUid: accountUid,
                            accountName: accountName,
                            remoteId: playlist.id,
                            title: playlist.name,
                            songCount: playlist.songCount,
                            isPlaylist: true,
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
                      showAlbum: true,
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
