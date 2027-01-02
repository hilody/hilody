import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../playback/ui/play_mark_for.dart';
import '../../../playback/ui/track_block.dart';
import '../../../playback/ui/track_row_cover.dart';
import '../../domain/contract/online_card.dart';
import '../../state/match/match_states.dart';
import '../../state/search/online_play.dart';
import '../match/match_line.dart';
import '../menus/online_menu_actions.dart';
import '../menus/online_menu_present.dart' show browsedPluginBlock;
import '../menus/online_song_info_tap.dart' show playNextIfAvailable;
import 'online_card_cover.dart';
import 'online_card_lines.dart';
import 'online_card_open.dart';
import 'online_favorite_button.dart';
import 'online_row_actions.dart';
import 'online_source_name.dart';

/// One row of a `list` section or an album, playlist or artist page. What a
/// tap and a long press do is [OnlineCardActions]' rule: a track plays through
/// [onPlay] and has a ♥, a ⋮ and a song menu; an album, playlist or artist
/// opens its page when the plugin declares it, and its card menu; other kinds
/// do nothing. The row that was last played from this page and is the current
/// track shows the playing look.
///
/// Only a track card is numbered ([rank] or [number]); an album, playlist or
/// artist card in a numbered list keeps its cover and has no number. The two
/// lines under the title come from [onlineCardLines].
class OnlineCardRow extends ConsumerWidget {
  const OnlineCardRow({
    super.key,
    required this.card,
    required this.listKey,
    this.rank,
    this.number,
    this.positionMax,
    this.showPlays = false,
    this.showAlbum = true,
    this.onPlay,
    this.mark,
    this.playing,
  }) : assert(rank == null || number == null, 'a row has one number');

  final OnlineCard card;
  final OnlineListKey listKey;

  /// Place in a list the plugin ranked (1-based, every card of the list
  /// counted): the first three are emphasised.
  final int? rank;

  /// Track number of an album or playlist page (1-based, plugin order).
  final int? number;

  /// The largest number of the list, so the number column lines up.
  final int? positionMax;

  /// Third line of a track that has no subtitle: the play count when the
  /// plugin gave one.
  final bool showPlays;

  /// Third line of a track that has neither a subtitle nor a shown play
  /// count: its album name. Off on an album's own page, where it would repeat.
  final bool showAlbum;

  /// Plays a track row; null = no tap. Ignored for a card that is not a track.
  final VoidCallback? onPlay;

  /// As [OnlineCardCover.mark].
  final String? mark;

  /// Whether this row is the song playing, when the caller keeps that mark
  /// itself (a list of several sources); null reads it from [listKey].
  final bool? playing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final play = onPlay;
    return OnlineCardActions(
      card: card,
      listKey: listKey,
      onPlay: play == null ? null : (_) => play(),
      playNext: (container, root, runner) => playNextIfAvailable(
        root,
        browsedPluginBlock(
          container,
          AppLocalizations.of(root),
          listKey.installId,
          card,
        ),
        () => OnlineMenuActions(
          container,
          listKey.installId,
        ).queue(root, runner, [card], next: true),
      ),
      builder: (context, onTap, _) => _row(context, ref, onTap),
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, VoidCallback? onTap) {
    final l10n = AppLocalizations.of(context);
    final playing = this.playing ?? watchOnlineCardPlaying(ref, listKey, card);
    final duration = card.duration;
    final track = card.kind == OnlineCardKind.track;
    final lines = onlineCardLines(
      l10n,
      card,
      sourceName: watchOnlineSourceName(ref, listKey.installId, card),
      showPlays: showPlays,
      showAlbum: showAlbum,
    );
    final stopped = watchStoppedBlock(ref, l10n, current: playing);
    final match = track
        ? ref.watch(
            rowMatchProvider((installId: listKey.installId, itemId: card.id)),
          )
        : null;
    return KMediaCard(
      title: card.title,
      line2: lines.line2,
      line3: stopped?.line ?? matchLine(l10n, match) ?? lines.line3,
      line3Strong: stopped != null,
      // "chạm để chọn" stays readable at large text.
      line3Splits: match?.phase == MatchPhase.unsure,
      line3Accent: match?.phase == MatchPhase.ok && playing,
      dimmed: match?.phase == MatchPhase.none,
      semanticsNote: rowSemanticsNote(
        l10n,
        stopped,
        // The picture on the cover says nothing to a screen reader.
        mark == null ? null : l10n.libraryRowSourceNote(mark!),
      ),
      leading: TrackRowCover(
        picture: MatchCover(
          match: match,
          radius: KMediaCard.coverRadius,
          cover: OnlineCardCover(
            installId: listKey.installId,
            card: card,
            dimension: KMediaCard.coverSize,
            radius: KMediaCard.coverRadius,
            mark: mark,
          ),
        ),
        current: playing,
        mark: stopped == null,
      ),
      position: track ? rank ?? number : null,
      ranked: track && rank != null,
      positionMax: positionMax,
      playMark: playMarkFor(ref, current: playing),
      circleLeading: card.kind == OnlineCardKind.artist,
      top: duration == null ? null : Text(formatClock(duration)),
      bottom: track
          ? OnlineFavoriteButton(installId: listKey.installId, card: card)
          : null,
      trailing: track ? onlineSongMoreButton(context, card, listKey) : null,
      current: playing,
      currentLabel: currentRowLabel(
        ref,
        current: playing,
        playingLabel: l10n.libraryNowPlaying,
        loadingLabel: l10n.playbackRowLoading,
      ),
      onTap: onTap,
    );
  }
}
