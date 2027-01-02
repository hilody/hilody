import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../playback/ui/play_mark_for.dart';
import '../../../playback/ui/track_row_cover.dart';
import '../../domain/contract/online_card.dart';
import '../../state/match/match_states.dart';
import '../../state/search/online_list_key.dart' show OnlineListKey;
import '../match/match_line.dart';
import 'online_card_cover.dart';
import 'online_card_lines.dart';
import 'online_card_open.dart';
import 'online_favorite_button.dart';
import 'online_source_name.dart';

/// A card of a `shelf` section or a grid, drawn like the local card of the
/// same kind: an album a filled card; a track a filled card with `album •
/// length`, a ♥ on the cover and the playing look; a playlist a plain card
/// with a rounded cover; an artist a plain round photo with centred text.
/// Line 2 is the one of the same kind's row ([onlineCardLines]).
///
/// What a tap and a long press do is [OnlineCardActions]' rule: a track plays
/// through [onPlay] and opens the song menu; an album, playlist or artist of
/// a plugin that declares the page opens it and its card menu; other cards do
/// nothing.
///
/// A grid or shelf holding several kinds gives its cells the height of
/// [onlineCardFooterExtent] and passes it as [cellFooterExtent]; the tile keeps
/// its own kind's height at the top of the cell.
class OnlineCardTile extends ConsumerWidget {
  const OnlineCardTile({
    super.key,
    required this.card,
    required this.listKey,
    this.onPlay,
    this.cellFooterExtent,
    this.mark,
    this.placeName,
  });

  final OnlineCard card;
  final OnlineListKey listKey;

  /// Plays a track card with the queue of the shelf or grid it is in.
  final PlayCard? onPlay;

  /// The footer height the grid or shelf gives its cells
  /// ([onlineCardFooterExtent] of all its cards); null = this card's own. A
  /// card shorter than that keeps its own height at the top of the cell and
  /// the strip under it is empty: it neither taps nor opens a menu.
  final double? cellFooterExtent;

  /// As [OnlineCardCover.mark]; never on the round photo of an artist.
  final String? mark;

  /// Put at the start of line 2 of an artist, which has no mark to say where it is from.
  final String? placeName;

  /// Cover corners of a plain playlist card, as the local playlist card.
  static final BorderRadius playlistCoverRadius = BorderRadius.circular(14);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final playing = watchOnlineCardPlaying(ref, listKey, card);
    final nowLabel = currentRowLabel(
      ref,
      current: playing,
      playingLabel: l10n.libraryNowPlaying,
      loadingLabel: l10n.playbackRowLoading,
    );
    var lines = onlineCardLines(
      l10n,
      card,
      sourceName: watchOnlineSourceName(ref, listKey.installId, card),
    );
    final place = placeName;
    // The fallback line already ends with the source's name.
    if (place != null &&
        card.kind == OnlineCardKind.artist &&
        !lines.line2.endsWith(place)) {
      lines = (line2: '$place · ${lines.line2}', line3: lines.line3);
    }
    final match = card.kind == OnlineCardKind.track
        ? ref.watch(
            rowMatchProvider((installId: listKey.installId, itemId: card.id)),
          )
        : null;
    final own = onlineCardFooterExtent(MediaQuery.textScalerOf(context), [
      card,
    ]);
    final strip = math.max(0.0, (cellFooterExtent ?? own) - own);
    return Padding(
      padding: EdgeInsets.only(bottom: strip),
      child: OnlineCardActions(
        card: card,
        listKey: listKey,
        onPlay: onPlay,
        builder: (context, onTap, onMenu) =>
            _card(l10n, lines, match, playing, nowLabel, onTap, onMenu),
      ),
    );
  }

  Widget _card(
    AppLocalizations l10n,
    ({String line2, String? line3}) lines,
    RowMatch? match,
    bool playing,
    String nowLabel,
    VoidCallback? onTap,
    VoidCallback? onMenu,
  ) {
    final menuLabel = onMenu == null ? null : l10n.libraryMenuMore;
    Widget cover(double side, BorderRadius? radius) => OnlineCardCover(
      installId: listKey.installId,
      card: card,
      dimension: side,
      radius: radius,
      mark: card.kind == OnlineCardKind.artist ? null : mark,
      onCard: true,
    );
    // The picture on the cover says nothing to a screen reader.
    final source = mark;
    final note = source == null || card.kind == OnlineCardKind.artist
        ? null
        : l10n.libraryRowSourceNote(source);
    return switch (card.kind) {
      OnlineCardKind.track => KGridCard(
        filled: true,
        title: card.title,
        subtitle: lines.line2,
        detail: matchLine(l10n, match) ?? onlineCardDetail(card),
        detailAccent: match?.phase == MatchPhase.ok && playing,
        dimmed: match?.phase == MatchPhase.none,
        current: playing,
        currentLabel: nowLabel,
        coverBadge: OnlineFavoriteButton(
          installId: listKey.installId,
          card: card,
        ),
        semanticsNote: note,
        onTap: onTap,
        menuLabel: menuLabel,
        onMenu: onMenu,
        coverBuilder: (context, side) => TrackRowCover(
          picture: MatchCover(
            match: match,
            radius: KGridCard.filledCoverRadius,
            cover: cover(side, KGridCard.filledCoverRadius),
          ),
          current: playing,
          radius: KGridCard.filledCoverRadius,
        ),
      ),
      OnlineCardKind.album => KGridCard(
        filled: true,
        title: card.title,
        subtitle: lines.line2,
        semanticsNote: note,
        onTap: onTap,
        menuLabel: menuLabel,
        onMenu: onMenu,
        coverBuilder: (context, side) =>
            cover(side, KGridCard.filledCoverRadius),
      ),
      OnlineCardKind.playlist => KGridCard(
        title: card.title,
        subtitle: lines.line2,
        semanticsNote: note,
        onTap: onTap,
        menuLabel: menuLabel,
        onMenu: onMenu,
        coverBuilder: (context, side) => cover(side, playlistCoverRadius),
      ),
      OnlineCardKind.artist => KGridCard(
        circle: true,
        title: card.title,
        subtitle: lines.line2,
        onTap: onTap,
        menuLabel: menuLabel,
        onMenu: onMenu,
        coverBuilder: (context, side) => cover(side, null),
      ),
    };
  }
}
