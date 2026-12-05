import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/songs/song_tile_cover.dart' show SongPlayingOverlay;
import '../../../playback/state/playback_providers.dart';
import '../../domain/contract/online_card.dart';
import '../../state/search/online_play.dart';
import 'online_card_cover.dart';
import 'online_card_open.dart';
import 'online_favorite_button.dart';
import 'online_row_actions.dart';
import '../../../foundation/format/duration_clock.dart';

/// One row of a `list` section or an album page. A track plays on tap and has
/// a ♥, a ⋮ and a menu (long press, right click, menu key); an album or artist
/// row opens its page when the plugin declares it, and its card menu (see
/// [OnlineCardOpen]); other kinds do nothing. The row that was last played
/// from this page and is the current track shows the playing look.
class OnlineSongRow extends ConsumerWidget {
  const OnlineSongRow({
    super.key,
    required this.card,
    required this.listKey,
    this.rank,
    this.number,
    this.position,
    this.showPlays = false,
    this.showAlbum = true,
    this.onPlay,
  }) : assert(
         (rank == null ? 0 : 1) +
                 (number == null ? 0 : 1) +
                 (position == null ? 0 : 1) <=
             1,
         'a row has one number',
       );

  final OnlineCard card;
  final OnlineListKey listKey;

  /// Position in a list the plugin ranked (1-based); shown on the cover.
  final int? rank;

  /// Track number of an album page (1-based, plugin order): a badge on the
  /// cover, like the track number on library album pages. Also tags a track
  /// that has lyrics.
  final int? number;

  /// Numbered-column mode (no cover, the number replaces it, the equalizer
  /// while it plays). Not used by any page now; kept for a later setting that
  /// chooses numbered rows over covers.
  final int? position;

  /// Third line of a track that has no subtitle: the play count when the
  /// plugin gave one.
  final bool showPlays;

  /// Third line of a track that has neither a subtitle nor a shown play
  /// count: its album name. Off on an album's own page, where it would repeat.
  final bool showAlbum;

  /// Null for a card that is not a track.
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (card.kind == OnlineCardKind.track) {
      return onlineSongMenuRegion(
        context,
        card,
        listKey,
        child: _row(context, ref, onPlay),
      );
    }
    return OnlineCardOpen(
      card: card,
      installId: listKey.installId,
      builder: (context, onOpen) => _row(context, ref, onOpen),
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, VoidCallback? onTap) {
    final l10n = AppLocalizations.of(context);
    final id = ref.watch(playedIdsProvider(listKey).select((m) => m[card.id]));
    final playing = id != null && ref.watch(isCurrentTrackProvider(id));
    final duration = card.duration;
    final round = card.kind == OnlineCardKind.artist;
    final track = card.kind == OnlineCardKind.track;
    final plays = card.plays;
    // One plugin field per line: line 2 is the artist, line 3 the subtitle.
    final line2 = track
        ? (card.artist ?? l10n.libraryInfoUnknownArtist)
        : card.artist;
    final line3 = !track
        ? card.subtitle
        : card.subtitle ??
              (showPlays && plays != null
                  ? l10n.onlinePlaysCount(plays)
                  : null) ??
              (showAlbum ? card.album?.name : null);
    return KMediaCard(
      title: card.title,
      titleLabel: (number != null || position != null) && card.hasLyrics
          ? l10n.onlineLyricsBadge
          : null,
      line2: line2,
      line3: line3,
      leading: position == null ? _cover(playing) : null,
      position: position,
      circleLeading: round,
      top: duration == null ? null : Text(formatClock(duration)),
      bottom: track
          ? OnlineFavoriteButton(installId: listKey.installId, card: card)
          : null,
      trailing: track ? onlineSongMoreButton(context, card, listKey) : null,
      current: playing,
      currentLabel: l10n.libraryNowPlaying,
      onTap: onTap,
    );
  }

  Widget _cover(bool playing) {
    final cover = OnlineCardCover(
      installId: listKey.installId,
      card: card,
      dimension: KMediaCard.coverSize,
      radius: KMediaCard.coverRadius,
    );
    final rank = this.rank;
    final badge = rank ?? number;
    if (badge == null && !playing) return cover;
    return Stack(
      children: [
        cover,
        // Same mark over the cover as library rows.
        if (playing)
          const Positioned.fill(
            child: SongPlayingOverlay(radius: KMediaCard.coverRadius),
          ),
        if (badge != null)
          PositionedDirectional(
            bottom: KSpace.x1,
            end: KSpace.x1,
            child: KCoverNumberBadge(
              number: badge,
              top: rank != null && rank <= 3,
            ),
          ),
      ],
    );
  }
}
