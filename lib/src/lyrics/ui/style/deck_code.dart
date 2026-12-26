import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/track_art.dart';
import '../../../text/domain/line_reading.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../../domain/reading/reading_prefs.dart';
import '../translation/line_translation.dart';
import 'code_row.dart';
import 'lyric_rows.dart';
import 'lyrics_style_look.dart';

/// Line size on the card.
const double _size = 22;

/// Lines after the sung one that are asked for; no card holds more.
const int _next = 6;

/// The sung line as code on the tall card, then the numbers of the lines to
/// come, as far as whole rows fit. A line taller than the card follows its
/// caret.
class CodeDeck extends StatefulWidget {
  const CodeDeck({super.key, required this.card, required this.rows});

  final LyricsDeckCard card;
  final List<LyricRow> rows;

  @override
  State<CodeDeck> createState() => _CodeDeckState();
}

class _CodeDeckState extends State<CodeDeck> {
  /// How much of the sung row is scrolled off the top.
  double _shift = 0;

  @override
  void didUpdateWidget(CodeDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.card.index != widget.card.index) _shift = 0;
  }

  void _onCaret(int index, RenderBox sweep, Rect cell) {
    final box = context.findRenderObject();
    if (!mounted || box is! RenderBox || !sweep.attached) return;
    final bottom =
        MatrixUtils.transformRect(sweep.getTransformTo(box), cell).bottom +
        _shift;
    final shift = math.max(0.0, bottom - widget.card.room);
    if ((shift - _shift).abs() > 0.5) setState(() => _shift = shift);
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final first = math.max(card.index, 0);
    final last = math.min(card.lines.length, first + 1 + _next);
    return SizedBox(
      height: card.room,
      child: KWholeRows(
        limit: card.room,
        shift: _shift,
        children: [
          for (var i = first; i < last; i++)
            _row(i, current: i == card.index),
        ],
      ),
    );
  }

  Widget _row(int i, {required bool current}) {
    final card = widget.card;
    final line = card.lines[i];
    // The card works out the reading and translation of the sung line only.
    final original = current && card.sung != null ? card.original : null;
    final translated = current ? card.translated : null;
    return CodeRow(
      key: ValueKey(i),
      pressable: false,
      awake: card.visible,
      room: current ? card.room : double.infinity,
      data: widget.rows[i],
      onCaret: _onCaret,
      parts: LyricsRowParts(
        index: i,
        line: line,
        phase: current ? LyricPhase.current : LyricPhase.upcoming,
        dim: LyricsDim.light,
        align: LyricsAlign.start,
        size: _size,
        duration: Duration.zero,
        onTap: () {},
        words: (_) => const SizedBox.shrink(),
        reply: null,
        replies: false,
        ruby: false,
        nextRuby: false,
        art: TrackArt.none,
        bubbleMax: ({required big}) => double.infinity,
        active: AlwaysStoppedAnimation(card.index),
        trackId: card.trackId,
        column: card.width,
        translation: translated == null
            ? null
            : LineTranslation(
                text: translated,
                replace: card.replace,
                rtl: card.rtl != null,
              ),
        reading: original == null
            ? null
            : LineReading(displayText: original, text: card.readingText),
        readingSize: ReadingSize.medium,
        locale: card.locale,
        clock: current ? card.position : null,
      ),
    );
  }
}
