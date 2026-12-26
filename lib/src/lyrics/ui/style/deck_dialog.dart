import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/state/track_info_providers.dart';
import '../../domain/lyric_speaker.dart';
import '../../domain/lyric_stanzas.dart';
import '../../domain/lyrics.dart';
import '../deck_roll_clock.dart';
import 'dialog_art.dart';
import 'dialog_box.dart';
import 'dialog_look.dart';
import 'lyrics_style_look.dart';

/// Most rows of words of the box on the deck.
const int _cardRows = 2;

/// From the edges of the screen to the box: under it over a system bar and
/// without one, and at its sides with the built-in frame and a skin's.
const double _overBar = 12;
const double _overEdge = 16;
const double _side = 12;
const double _skinSide = 14;

/// The deck's lyrics page as a dialog: a box of two rows with a small picture,
/// no scene and no next line. A low row has one row of words and, when it can
/// hold it, one of the translation, with no picture or name. The page is one
/// tap target; the box takes none.
class DialogDeck extends ConsumerWidget {
  const DialogDeck({super.key, required this.look, required this.card});

  final DialogLyricsLook look;
  final LyricsDeckCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(trackInfoProvider(card.trackId)).value;
    final drawing = look.drawing;
    final low = card.low;
    // The box has room for a small picture inside the frame only.
    final portrait = drawing.spec.portrait;
    final face = DialogFace(
      name: low
          ? ''
          : lyricSpeaker(
              title: info?.title ?? '',
              artist: info?.artist,
              artists: info?.artists ?? const [],
            ),
      // Large text leaves no room beside the words.
      picture: card.big || low
          ? null
          : (side) => DialogPortrait(
              trackId: card.trackId,
              side: side,
              spec: portrait,
              inside: true,
              corner: drawing.corner,
            ),
      inside: true,
      bare: low,
    );
    final sung = card.sung;
    final at = card.at;
    final ({Duration start, Duration end})? gap;
    if (sung != null) {
      gap = null;
    } else if (at >= 0 && at < card.lines.length) {
      final end = look.ends[at];
      gap = end == null ? null : (start: card.lines[at].time, end: end);
    } else {
      // As on the lyrics screen, a short wait shows nothing.
      gap =
          card.lines.isNotEmpty &&
              lyricGapShown(
                const [LyricLine(Duration.zero, '')],
                [card.lines.first.time],
                0,
              )
          ? (start: Duration.zero, end: card.lines.first.time)
          : null;
    }
    // A row too low for both keeps the words.
    final room88 = MediaQuery.textScalerOf(context).scale(88);
    final cramped = card.room < room88;
    final translated = cramped && !card.replace ? null : card.translated;
    final pending = !cramped && card.pending;
    final replace = card.replace && translated != null;
    final added =
        card.readingText != null || (!replace && translated != null) || pending;
    final DialogTrim trim = low
        ? (top: 8, bottom: 11)
        : added || replace
        ? (top: 3, bottom: 2)
        : (top: 0, bottom: 0);
    final said = sung == null
        ? DialogSaid(text: '', gap: gap)
        : DialogSaid(
            text: replace ? translated : card.original!,
            words: replace ? const [] : card.words,
            above: replace && !low ? card.original : null,
            reading: card.readingText,
            translation: replace ? null : translated,
            rtl: card.rtl == TextDirection.rtl,
            locale: card.locale,
          );
    final size = dialogTextSize(0) * drawing.type.scale;
    TextStyle words() => dialogTextStyle(
      context,
      size,
      card.locale,
      weight: drawing.type.weight,
      height: drawing.type.height,
    );
    final chrome = dialogChrome(context, face, drawing.spec.frame, trim);
    final rise = face.rise(
      big: card.big,
      scaler: MediaQuery.textScalerOf(context),
    );
    final under = card.foot > 0 ? _overBar : _overEdge;
    final sides = drawing.skin == null ? _side : _skinSide;
    final room = math.max(0.0, card.room - under - rise - chrome.height);
    final width = math.max(1.0, card.width - 2 * sides - chrome.width);
    final fit = dialogFit(
      context,
      lines: card.lines,
      line: (i) => DialogSaid(text: card.lines[i].text).rubyText(words(), .5),
      reading: (_) => card.readingText,
      translated: translated != null || pending,
      width: width,
      maxHeight: room,
      maxRows: low ? 1 : _cardRows,
      maxSubRows: 1,
      subScale: drawing.subScale,
    );
    return SizedBox(
      height: card.room,
      child: Padding(
        padding: EdgeInsets.fromLTRB(sides, 0, sides, under),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: DeckRollClock(
            lyrics: card.lyrics,
            index: sung == null ? -1 : at,
            words: card.words,
            visible: card.visible,
            builder: (context, position, range, onRolls) => DialogBox(
              said: said,
              fit: fit,
              face: face,
              height: math.min(fit.height, room),
              width: width,
              size: size,
              position: card.position,
              line: sung ?? const LyricLine(Duration.zero, ''),
              running: card.visible && card.index == at,
              big: card.big,
              pending: pending,
              scrolls: false,
              drawing: drawing,
              trim: trim,
              roll: range == null
                  ? null
                  : (
                      position: card.words.isEmpty ? position : card.position,
                      range: range,
                      onRolls: onRolls,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
