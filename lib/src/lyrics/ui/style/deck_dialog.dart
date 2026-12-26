import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/state/track_info_providers.dart';
import '../../domain/lyric_speaker.dart';
import '../../domain/lyric_stanzas.dart';
import '../../domain/lyrics.dart';
import 'dialog_art.dart';
import 'dialog_box.dart';
import 'dialog_look.dart';
import 'lyrics_style_look.dart';

/// Most rows of words of the box in the card.
const int _cardRows = 2;

/// The bottom card as a dialog: a box of two rows with a small picture, no
/// scene and no next line. The page is one tap target; the box takes none.
class DialogDeck extends ConsumerWidget {
  const DialogDeck({super.key, required this.look, required this.card});

  final DialogLyricsLook look;
  final LyricsDeckCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(trackInfoProvider(card.trackId)).value;
    final drawing = look.drawing;
    // The card has room for a small picture inside the frame only.
    final portrait = drawing.spec.portrait;
    final face = DialogFace(
      name: lyricSpeaker(
        title: info?.title ?? '',
        artist: info?.artist,
        artists: info?.artists ?? const [],
      ),
      // Large text leaves no room beside the words.
      picture: card.big
          ? null
          : (side) => DialogPortrait(
              trackId: card.trackId,
              side: side,
              spec: portrait,
              inside: true,
              corner: drawing.corner,
            ),
      inside: true,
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
    final translated = card.translated;
    final replace = card.replace && translated != null;
    final said = sung == null
        ? DialogSaid(text: '', gap: gap)
        : DialogSaid(
            text: replace ? translated : card.original!,
            words: replace ? const [] : card.words,
            above: replace ? card.original : null,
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
    final chrome = dialogChrome(context, face, drawing.spec.frame);
    final rise = face.rise(
      big: card.big,
      scaler: MediaQuery.textScalerOf(context),
    );
    final room = math.max(0.0, card.room - rise - chrome.height);
    final fit = dialogFit(
      context,
      lines: card.lines,
      line: (i) => DialogSaid(text: card.lines[i].text).rubyText(words(), .5),
      reading: (_) => card.readingText,
      translated: card.replies || card.translated != null || card.pending,
      width: math.max(1, card.width - chrome.width),
      maxHeight: room,
      maxRows: _cardRows,
      maxSubRows: 1,
      subScale: drawing.subScale,
    );
    return SizedBox(
      height: card.room,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: DialogBox(
          said: said,
          fit: fit,
          face: face,
          height: math.min(fit.height, room),
          width: math.max(1, card.width - chrome.width),
          size: size,
          position: card.position,
          line: sung ?? const LyricLine(Duration.zero, ''),
          running: card.visible && card.index == at,
          big: card.big,
          pending: card.pending,
          scrolls: false,
          drawing: drawing,
        ),
      ),
    );
  }
}
