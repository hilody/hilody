import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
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
    this.position,
    this.showPlays = false,
    this.onPlay,
  }) : assert(rank == null || position == null, 'a row has one number');

  final OnlineCard card;
  final OnlineListKey listKey;

  /// Position in a list the plugin ranked (1-based); shown on the cover.
  final int? rank;

  /// Track number of an album page (1-based, plugin order): the row has no
  /// cover, draws the number (the equalizer while it plays) and tags a track
  /// that has lyrics.
  final int? position;

  /// Appends "· N lượt nghe" to the second line when the plugin gave a count.
  final bool showPlays;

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
    final line2 = [
      card.artist ?? card.subtitle,
      if (showPlays && plays != null) l10n.onlinePlaysCount(plays),
    ].whereType<String>().join(' · ');
    return KMediaCard(
      title: card.title,
      titleLabel: position != null && card.hasLyrics
          ? l10n.onlineLyricsBadge
          : null,
      line2: line2.isEmpty ? null : line2,
      leading: position == null ? _cover() : null,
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

  Widget _cover() {
    final cover = OnlineCardCover(
      installId: listKey.installId,
      card: card,
      dimension: KMediaCard.coverSize,
      radius: KMediaCard.coverRadius,
    );
    final rank = this.rank;
    if (rank == null) return cover;
    return Stack(
      children: [
        cover,
        PositionedDirectional(
          bottom: KSpace.x1,
          end: KSpace.x1,
          child: KCoverNumberBadge(number: rank, top: rank <= 3),
        ),
      ],
    );
  }
}
