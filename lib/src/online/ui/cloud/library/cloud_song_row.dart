import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/format/duration_clock.dart';
import '../../../../library/ui/covers/source_mark.dart';
import '../../../../library/ui/menus/more_button.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/ui/play_mark_for.dart';
import '../../../../playback/ui/track_block.dart';
import '../../../../playback/ui/track_row_cover.dart';
import '../../menus/online_song_info_tap.dart';
import '../cloud_kinds.dart';
import 'cloud_cover.dart';
import 'cloud_menus.dart';
import 'cloud_play.dart';
import 'cloud_track_resolve.dart';

/// One song row on a cloud search results list, album page, or playlist page.
class CloudSongRow extends ConsumerWidget {
  const CloudSongRow({
    super.key,
    required this.kind,
    required this.accountUid,
    required this.accountName,
    required this.listKey,
    required this.song,
    required this.onPlay,
    this.number,
    this.positionMax,
    this.showAlbum = true,
    this.ownAlbumId,
    this.ownArtistId,
    this.localCoverKey,
    this.anyAccount = false,
    this.marked = false,
    this.played,
  });

  /// The row is outside the page of its account (see [CloudCover.anyAccount]).
  final bool anyAccount;

  /// The cover carries the account's source and a screen reader hears the
  /// account's name: the row is in a list of several places.
  final bool marked;

  /// The track last played from this row, when the list keeps it itself.
  final TrackId? played;

  final CloudKind kind;
  final String accountUid;
  final String accountName;
  final String listKey;
  final CloudSongItem song;
  final VoidCallback onPlay;
  final int? number;
  final int? positionMax;
  final bool showAlbum;
  final String? ownAlbumId;
  final String? ownArtistId;
  final String? localCoverKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final playedId =
        played ??
        ref.watch(
          cloudPlayedIdsProvider(listKey).select((m) => m[song.locator]),
        );
    final playing =
        playedId != null && ref.watch(isCurrentTrackProvider(playedId));
    final duration = cloudSongDuration(song);
    final tags = song.serverTags;
    final album = tags?.album?.trim();
    final albumArtist =
        tags?.albumArtists.firstOrNull ?? tags?.artists.firstOrNull;
    void openMenu({required bool viaKeyboard}) => unawaited(
      openCloudSongMenu(
        context,
        kind: kind,
        accountUid: accountUid,
        accountName: accountName,
        song: song,
        ownAlbumId: ownAlbumId,
        ownArtistId: ownArtistId,
        anyAccount: anyAccount,
        viaKeyboard: viaKeyboard,
      ),
    );
    final stopped = watchStoppedBlock(ref, l10n, current: playing);
    final Widget cover = CloudCover(
      kind: kind,
      accountUid: accountUid,
      anyAccount: anyAccount,
      coverRef: tags?.coverRef,
      placeholderSeed: song.locator,
      dimension: KMediaCard.coverSize,
      radius: KMediaCard.coverRadius,
      trackLocators: [song.locator],
      fileLocator: song.listedCover ? song.locator : null,
      localCoverKey: localCoverKey,
      albumTitle: album,
      albumArtist: albumArtist,
    );
    return KContextRegion(
      onOpen: (at) => openMenu(viaKeyboard: at == null),
      child: remoteSongInfoShortcut(
        context,
        playNext: (container, root, runner) => playNextIfAvailable(
          root,
          browsedCloudBlock(
            container,
            l10n,
            kind: kind,
            accountUid: accountUid,
            accountName: accountName,
            readIds: () => existingCloudSongIds(container, accountUid, song),
          ),
          () => queueCloudSongs(
            container,
            root,
            runner,
            accountUid: accountUid,
            songs: [song],
            next: true,
          ),
        ),
        resolve: (container) => resolveCloudTrack(container, accountUid, song),
        child: KMediaCard(
          title: cloudSongTitle(song),
          line2: cloudSongArtist(song) ?? l10n.libraryInfoUnknownArtist,
          line3:
              stopped?.line ??
              (showAlbum && album != null && album.isNotEmpty ? album : null),
          line3Strong: stopped != null,
          semanticsNote: rowSemanticsNote(
            l10n,
            stopped,
            marked ? l10n.libraryRowSourceNote(accountName) : null,
          ),
          leading: TrackRowCover(
            picture: marked
                ? Stack(
                    clipBehavior: Clip.none,
                    children: [
                      cover,
                      SourceCornerBadge(
                        builder: (size) =>
                            SourceMark.cloud(accountUid, size: size),
                      ),
                    ],
                  )
                : cover,
            current: playing,
            mark: stopped == null,
          ),
          position: number,
          positionMax: positionMax,
          playMark: playMarkFor(ref, current: playing),
          top: duration == null ? null : Text(formatClock(duration)),
          bottom: CloudFavoriteButton(accountUid: accountUid, song: song),
          trailing: LibraryMoreButton(
            onPressed: ({required viaKeyboard}) =>
                openMenu(viaKeyboard: viaKeyboard),
          ),
          current: playing,
          currentLabel: currentRowLabel(
            ref,
            current: playing,
            playingLabel: l10n.libraryNowPlaying,
            loadingLabel: l10n.playbackRowLoading,
          ),
          onTap: onPlay,
        ),
      ),
    );
  }
}
