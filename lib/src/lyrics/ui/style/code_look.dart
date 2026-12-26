import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../../text/domain/line_reading.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../../domain/reading/reading_prefs.dart';
import '../translation/line_translation.dart';
import 'code_row.dart';
import 'deck_code.dart';
import 'lyric_rows.dart';
import 'lyrics_style_look.dart';

/// Where the first row of the sung line stands, and how close to the top and
/// the bottom the row with the caret may come.
const double _anchor = 0.46;
const double _edge = 0.12;

/// Size of the words, against the line size.
const double codeWordScale = 0.8;

/// The lyrics as code: a line is a statement, typed as it is sung.
class CodeLyricsLook extends LyricsStyleLook {
  CodeLyricsLook(this.lines);

  final List<LyricLine> lines;
  late final List<LyricRow> _rows = lyricRows(lines);

  ValueListenable<KLocateSide>? _browsing;
  VoidCallback? _follow;

  /// The caret of the sung line as its row last told, in the row's own
  /// coordinates: they hold for the row built anew once it is scrolled back.
  ({int index, Rect cell})? _caret;

  @override
  double anchor({required bool replies}) => _anchor;

  @override
  bool get anchorsTop => true;

  @override
  bool get alignsLeft => true;

  @override
  bool get hints => true;

  @override
  double listPadding(double side, {required bool centered}) => 0;

  @override
  double get wordScale => codeWordScale;

  @override
  bool get marksPast => true;

  @override
  void attach({
    required ValueListenable<int> active,
    required Listenable scroll,
    required ValueListenable<Duration>? clock,
    required ValueListenable<KLocateSide> browsing,
    required VoidCallback follow,
  }) {
    _browsing = browsing;
    _follow = follow;
  }

  @override
  Widget row(BuildContext context, LyricsRowParts parts) => CodeRow(
    parts: parts,
    data: _rows[parts.index],
    browsing: _browsing,
    onCaret: _caretMoved,
  );

  @override
  double plainPadding(double side) => 0;

  /// A finished file: the same rows, no caret and nothing to press.
  @override
  Widget plainRow({
    required int index,
    required LyricLine line,
    required double size,
    required double column,
    required TrackId? trackId,
    required LineTranslation? translation,
    required LineReading? reading,
    required ReadingSize readingSize,
    required Locale? locale,
  }) => CodeRow(
    pressable: false,
    data: LyricRow(index: index),
    parts: LyricsRowParts(
      index: index,
      line: line,
      // Every line is there in full.
      phase: LyricPhase.past,
      dim: LyricsDim.off,
      align: LyricsAlign.start,
      size: size,
      duration: Duration.zero,
      onTap: () {},
      words: (_) => const SizedBox.shrink(),
      reply: null,
      replies: false,
      ruby: false,
      nextRuby: false,
      art: TrackArt.none,
      bubbleMax: ({required big}) => double.infinity,
      active: const AlwaysStoppedAnimation(-1),
      trackId: trackId,
      column: column,
      translation: translation,
      reading: reading,
      readingSize: readingSize,
      locale: locale,
      clock: null,
    ),
  );

  void _caretMoved(
    int index,
    RenderBox sweep,
    Rect cell, {
    required RenderObject row,
    required bool timed,
  }) {
    final before = _caret;
    final at = MatrixUtils.transformRect(sweep.getTransformTo(row), cell);
    _caret = (index: index, cell: at);
    // Along its row the caret asks for no scroll.
    if (before == null ||
        before.index != index ||
        (before.cell.top - at.top).abs() > 1) {
      _follow?.call();
    }
  }

  /// A line timed word by word is followed row by row, so the caret's row
  /// stays off both edges. Else nobody knows where the singer is: the whole
  /// line is shown from its top, as high as it has to go.
  @override
  double keptOffset(
    RenderObject line,
    double want, {
    required int index,
    required double height,
    required bool still,
  }) {
    if (line is! RenderBox || !line.hasSize) return want;
    final top = want + _anchor * height;
    if (still || index >= lines.length || lines[index].words.isEmpty) {
      return (top + line.size.height - (1 - _edge) * height)
          .clamp(want, double.infinity)
          .clamp(double.negativeInfinity, top - _edge * height);
    }
    final caret = _caret;
    if (caret == null || caret.index != index) return want;
    // The top of the line is the top of its row.
    final cell = caret.cell;
    final low = top + cell.bottom - (1 - _edge) * height;
    final high = top + cell.top - _edge * height;
    final kept = want < low ? low : want;
    return kept > high ? high : kept;
  }

  @override
  bool get deckLabelYields => true;

  @override
  Widget deckBody(BuildContext context, LyricsDeckCard card) =>
      CodeDeck(card: card, rows: _rows);
}
