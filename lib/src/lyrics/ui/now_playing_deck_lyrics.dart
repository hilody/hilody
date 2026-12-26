import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_id.dart';
import '../../plugins/domain/package/lyrics_spec.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_status.dart';
import '../domain/lyrics_style.dart';
import '../domain/reading/deck_reading.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/resolved_lyrics_style_provider.dart';
import '../state/reading/lyrics_reading_provider.dart';
import '../state/translation/translation_layout_provider.dart';
import 'deck_plain.dart';
import 'deck_scrolling.dart';
import 'deck_translation.dart';
import 'deck_words.dart';
import 'lyric_sweep.dart';
import 'now_playing_lyric_state.dart';
import 'now_playing_sung_line.dart';
import 'reading/reading_text_styles.dart' show readingLangLocale;
import 'style/lyrics_skin_paint.dart';
import 'style/lyrics_style_look.dart';
import 'sung_clock.dart';
import 'translation/line_translation.dart';

const double _top = 4;
const double _side = 24;

/// The action of a state looks this tall; the whole page takes the tap.
const double _actionHeight = 36;

/// From this text scale on the card shows less.
const double _bigText = 1.6;

/// The deck's lyrics page with a tall row: the line being sung on up to two
/// lines with its reading and translation, then as many next lines, dimmed, as
/// there is room for, or what the lyrics style shows instead; or the state in
/// words with its action under it. The whole page is one tap target, so the
/// action only looks like a button. It draws to [size] and cuts nothing.
class DeckLyrics extends ConsumerWidget {
  const DeckLyrics({
    super.key,
    required this.playing,
    required this.state,
    required this.size,
    required this.visible,
    this.foot = 0,
    this.moves,
  });

  /// What there is under [size] before the edge of the screen, and see
  /// `KGroundFade.moves`.
  final double foot;
  final Listenable? moves;

  final PlayingLyrics playing;
  final NowPlayingLyricState state;
  final Size size;

  /// Whether this page of the deck is the one shown: only then is a
  /// translation asked for.
  final bool visible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final lyrics = playing.lyrics;
    final id = playing.trackId;
    final synced = lyrics is LyricsShown && lyrics.lyrics.synced && id != null;
    final resolved = lyrics is LyricsShown
        ? ref.watch(resolvedLyricsStyleProvider)
        : const ResolvedLyricsStyle(plainLyricsStyle);
    final style = resolved.style;
    final big = scaler.scale(10) >= 10 * _bigText;
    final look = lyricsStyleLook(style, const [], skin: resolved.skin);
    final plain = lyrics is LyricsShown && !lyrics.lyrics.synced && id != null;
    // Lyrics drawn as words take the whole page.
    final words =
        big || style == LyricsStyle.list && resolved.skin?.scene == null;
    final top = plain || synced ? 0.0 : _top;
    final room = size.height - top;
    // The row of the deck, its label included, is low.
    final low =
        size.height - 27 + math.max(30, scaler.scale(16) + 6) <
        scaler.scale(120);
    if (synced && !words && !resolved.pending && look.scrollsOnDeck) {
      return DeckScrolling(
        trackId: id,
        lyrics: lyrics.lyrics,
        style: style,
        skin: resolved.skin,
        size: size,
        foot: foot,
        moves: moves,
        visible: visible,
        low: low,
      );
    }
    // A style that does not scroll there draws the whole page itself.
    if (synced && !words && !resolved.pending) {
      return _Sung(
        trackId: id,
        lyrics: lyrics.lyrics,
        room: size.height,
        width: size.width,
        visible: visible,
        style: style,
        skin: resolved.skin,
        big: big,
        foot: foot,
        moves: moves,
        low: low,
      );
    }
    final actionStyle = theme.textTheme.labelLarge!.copyWith(
      fontWeight: FontWeight.w700,
    );
    // Large text keeps the smaller sentence: two rows have to fit.
    final sentence = big ? SungLineRow.line : SungLineRow.deckState;
    final actionHeight = math.max(
      _actionHeight,
      (scaler.scale(actionStyle.fontSize!) * actionStyle.height! - 1e-6)
              .ceilToDouble() +
          2 * KSpace.x1,
    );
    final left = state.action == null ? room : room - actionHeight - KSpace.x2;
    Widget page(double end) => Padding(
      padding: const EdgeInsets.only(left: _side).copyWith(right: end),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: top),
          if ((synced || plain) && resolved.pending)
            SizedBox(height: room)
          else if (synced)
            _Sung(
              trackId: id,
              lyrics: lyrics.lyrics,
              room: room,
              width: size.width - _side - end,
              visible: visible,
              style: style,
              skin: resolved.skin,
              big: big,
              foot: foot,
              moves: moves,
              low: low,
            )
          else if (plain)
            lyricsSkinFace(
              resolved.skin,
              DeckPlain(
                trackId: id,
                lyrics: lyrics.lyrics,
                room: room,
                foot: foot,
                moves: moves,
                visible: visible,
                big: big,
                look: look,
                width: size.width - _side - end,
              ),
            )
          else if (state.text.isNotEmpty)
            // The action is laid out first; the sentence takes what is left.
            SizedBox(
              height: room,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: sentence.deckText(
                      context,
                      state.text,
                      color: theme.colorScheme.onSurface,
                      maxLines: left + 0.001 >= 2 * sentence.heightIn(context)
                          ? 2
                          : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (state.action case final action?) ...[
                    const SizedBox(height: KSpace.x2),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.18,
                          ),
                          borderRadius: KRadius.sm,
                        ),
                        child: SizedBox(
                          height: actionHeight,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: KSpace.x3,
                            ),
                            child: Center(
                              widthFactor: 1,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(action, style: actionStyle),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
    if (!plain || resolved.pending) return page(_side);
    return look.deckPlain(
      width: size.width,
      side: _side,
      scaler: scaler,
      page: page,
    );
  }
}

/// The synced part; it watches the line index itself.
class _Sung extends ConsumerStatefulWidget {
  const _Sung({
    required this.trackId,
    required this.lyrics,
    required this.room,
    required this.width,
    required this.visible,
    required this.style,
    required this.skin,
    required this.big,
    required this.foot,
    required this.moves,
    required this.low,
  });

  final LyricsSpec? skin;
  final LyricsStyle style;
  final bool big;
  final bool low;
  final double foot;
  final Listenable? moves;
  final TrackId trackId;
  final Lyrics lyrics;
  final double room;
  final double width;
  final bool visible;

  @override
  ConsumerState<_Sung> createState() => _SungState();
}

class _SungState extends ConsumerState<_Sung> {
  /// The look of the style, kept for the song.
  ({Lyrics of, LyricsStyle style, LyricsSpec? skin, LyricsStyleLook look})?
  _kept;

  LyricsStyleLook _look() {
    var kept = _kept;
    if (kept == null ||
        kept.style != widget.style ||
        !identical(kept.skin, widget.skin) ||
        !identical(kept.of, widget.lyrics)) {
      kept?.look.dispose();
      kept = _kept = (
        of: widget.lyrics,
        style: widget.style,
        skin: widget.skin,
        look: lyricsStyleLook(
          widget.style,
          widget.lyrics.lines,
          skin: widget.skin,
        ),
      );
    }
    return kept.look;
  }

  @override
  void dispose() {
    _kept?.look.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _Sung(:trackId, :lyrics, :room, :width, :visible) = widget;
    final index = ref.watch(playingLyricsLineProvider);
    final layout = ref.watch(translationLayoutProvider(trackId));
    final read = ref
        .watch(lyricsReadingProvider((trackId: trackId, lyrics: lyrics)))
        .asData
        ?.value;
    final locale = readingLangLocale(
      ref.watch(lyricsDetectedLangProvider((trackId: trackId, lyrics: lyrics))),
    );
    final lines = lyrics.lines;
    final look = _look();
    final at = look.deckLine(index);
    final sung = at < 0 || at >= lines.length || lines[at].isGap
        ? null
        : lines[at];

    return DeckTranslation(
      trackId: trackId,
      visible: visible,
      builder: (context, layout, view) {
        // Large text leaves room for words only, so every style draws those.
        // A scrolling scene has pictures of its own beside its rows.
        if (widget.big ||
            widget.style == LyricsStyle.list && widget.skin?.scene == null) {
          return lyricsSkinFace(
            widget.skin,
            DeckWords(
              lyrics: lyrics,
              index: index,
              room: room,
              foot: widget.foot,
              moves: widget.moves,
              visible: visible,
              low: widget.low,
              big: widget.big,
              reading: read,
              locale: locale,
              layout: layout,
              view: view,
              veils: look.veils,
            ),
          );
        }
        final of = sung == null || layout == null || view == null
            ? (text: null, pending: false)
            : lineTranslationOf(sung, view);
        // No bar pulses on a page nobody sees.
        final shown = (text: of.text, pending: visible && of.pending);
        final lineReading = sung == null
            ? null
            : deckReading(
                read?.readingFor(sung),
                translating: of.text != null || of.pending,
                low: widget.low,
                big: false,
                dialog: true,
              );
        final original = sung == null
            ? null
            : lineReading?.shownText(sung.text) ?? sung.text;
        final rtl = layout != null && layout.rtl ? TextDirection.rtl : null;

        // Over the stretches too: one clock for the whole song.
        return SungClock(
          lyrics: lyrics,
          line: sung,
          visible: visible,
          runsStill: look.deckClocksStill,
          builder: (context, position) {
            final words = position == null || sung == null
                ? const <LyricWord>[]
                : lyricShownWords(sung.words, sung.text, original!);
            final body = LyricsDeckCard(
              trackId: trackId,
              lyrics: lyrics,
              index: index,
              at: at,
              sung: sung,
              room: room,
              foot: widget.foot,
              width: width,
              visible: visible,
              big: widget.big,
              low: widget.low,
              original: original,
              readingText: lineReading != null && lineReading.hasText
                  ? lineReading.text
                  : null,
              translated: shown.text,
              pending: shown.pending,
              replace: shown.text != null && layout!.replace,
              rtl: rtl,
              locale: locale,
              position: position,
              words: words,
            );
            return lyricsSkinFace(
              widget.skin,
              Builder(builder: (context) => look.deckBody(context, body)),
            );
          },
        );
      },
    );
  }
}
