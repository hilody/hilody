import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../domain/lyrics.dart';
import 'chat_row.dart' show lyricGapSeconds;
import 'code_font.dart';
import 'lyric_rows.dart';

/// Finds the eight cells of a stretch without words, and its caret.
const Key codeGapKey = ValueKey('code-gap');
const Key codeGapCaretKey = ValueKey('code-gap-caret');

/// Eight cells and the seconds of a stretch without words.
class CodeGap extends ConsumerWidget {
  const CodeGap({
    super.key,
    required this.end,
    required this.line,
    required this.phase,
    required this.style,
    required this.accent,
    required this.caret,
    this.comment = codeDefaultComment,
  });

  final CodeComment comment;

  /// Blinks after the seconds of the stretch being sung.
  final ValueListenable<bool>? caret;

  final Duration end;
  final LyricLine line;
  final LyricPhase phase;
  final TextStyle style;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final (:total, :left) = lyricGapSeconds(
      ref,
      start: line.time,
      end: end,
      running: phase == LyricPhase.current,
    );
    final filled = switch (phase) {
      LyricPhase.past => 8,
      LyricPhase.upcoming => 0,
      LyricPhase.current => 8 * (total - left) ~/ total,
    };
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: comment.before),
          // One drawing: cells of their own would each land on the pixels in
          // their own way.
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: CustomPaint(
              key: codeGapKey,
              size: const Size(8 * _Cells.step - _Cells.gap, _Cells.side),
              painter: _Cells(filled, accent, style.color!),
            ),
          ),
          if (phase == LyricPhase.current)
            TextSpan(
              text: ' ${l10n.lyricsChatGapLeft(left)}',
              style: codeWriting(
                style,
                l10n.lyricsChatGapLeft(left),
                Theme.of(context).textTheme.bodyLarge!.fontFamily,
              ),
            ),
          if (comment.after.isNotEmpty) TextSpan(text: comment.after),
          if (caret != null)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: CustomPaint(
                key: codeGapCaretKey,
                size: Size(5, style.fontSize! * 1.2),
                painter: _Bar(caret!, accent),
              ),
            ),
        ],
      ),
    );
  }
}

/// The eight cells, the first [filled] of them full.
class _Cells extends CustomPainter {
  const _Cells(this.filled, this.fill, this.line);

  static const double side = 9;
  static const double gap = 4;
  static const double step = side + gap;

  final int filled;
  final Color fill;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 8; i++) {
      final cell = Rect.fromLTWH(i * step, 0, side, side);
      canvas.drawRect(
        i < filled ? cell : cell.deflate(0.5),
        Paint()
          ..color = i < filled ? fill : line
          ..style = i < filled ? PaintingStyle.fill : PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_Cells old) =>
      old.filled != filled || old.fill != fill || old.line != line;
}

/// The caret after the seconds.
class _Bar extends CustomPainter {
  _Bar(this.on, this.color) : super(repaint: on);

  final ValueListenable<bool> on;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (!on.value) return;
    canvas.drawRect(
      Rect.fromLTWH(size.width - 3, 0, 3, size.height),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_Bar old) => old.on != on || old.color != color;
}
