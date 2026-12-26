import 'dart:math' as math;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/track_art.dart';
import '../../../text/domain/line_reading.dart';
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
  /// The caret of the sung line, as its row last told.
  ({RenderBox sweep, Rect cell, bool timed})? _caret;

  /// How much of the sung row is scrolled off the top, and the height that
  /// holds whole rows of its words when they do not all fit.
  double _shift = 0;
  double? _cut;

  @override
  void didUpdateWidget(CodeDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.card;
    if (old.index != widget.card.index) {
      _caret = null;
      _shift = 0;
      _cut = null;
    } else if (old.room != widget.card.room) {
      // The caret has not moved in its words and will not say so again.
      WidgetsBinding.instance.addPostFrameCallback((_) => _place());
    }
  }

  void _onCaret(
    int index,
    RenderBox sweep,
    Rect cell, {
    required RenderObject row,
    required bool timed,
  }) {
    _caret = (sweep: sweep, cell: cell, timed: timed);
    _place();
  }

  /// Keeps the row of a timed caret on the card, a whole row at a time; else
  /// the line stands at its start.
  void _place() {
    if (!mounted) return;
    final box = context.findRenderObject();
    final caret = _caret;
    if (caret == null || box is! RenderBox || !caret.sweep.attached) return;
    final to = caret.sweep.getTransformTo(box);
    final words = MatrixUtils.transformRect(
      to,
      Offset.zero & caret.sweep.size,
    ).shift(Offset(0, _shift));
    final cell = MatrixUtils.transformRect(to, caret.cell);
    final top = cell.top + _shift;
    final row = caret.cell.height;
    final room = widget.card.room;
    var shift = 0.0;
    if (caret.timed && top + row > room + 0.5) {
      final above = math.max(0, ((room - row) / row).floor());
      shift = math.max(words.top, top - above * row);
    }
    double? cut;
    if (words.bottom - shift > room + 0.5) {
      final head = math.max(0.0, words.top - shift);
      cut = head + ((room - head) / row).floor() * row;
    }
    if ((shift - _shift).abs() > 0.5 || cut != _cut) {
      setState(() {
        _shift = shift;
        _cut = cut;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final first = math.max(card.index, 0);
    final last = math.min(card.lines.length, first + 1 + _next);
    return SizedBox(
      height: card.room,
      child: ClipRect(
        clipper: _Rows(_cut),
        child: KWholeRows(
          limit: card.room,
          shift: _shift,
          children: [
            for (var i = first; i < last; i++)
              _row(i, current: i == card.index),
          ],
        ),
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

/// Cuts the card under its last whole row.
class _Rows extends CustomClipper<Rect> {
  const _Rows(this.height);

  final double? height;

  @override
  Rect getClip(Size size) =>
      Offset.zero & Size(size.width, height ?? size.height);

  @override
  bool shouldReclip(_Rows old) => old.height != height;
}
