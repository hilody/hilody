import 'dart:math' as math;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../now_playing_sung_line.dart';
import 'deck_rows.dart';
import 'lyric_rows.dart';
import 'lyrics_style_look.dart';

/// Scale of the current line.
const double _currentScale = 1.02;

/// Horizontal room a line keeps inside its hover shape; the view takes it
/// off its own side padding so the text lines up with the area's margin.
const double lyricsLineInset = KSpace.x3;

/// Opacity of the `onSurface` fill behind the current line.
const double _fillAlpha = 0.08;

/// Finds the fill of a line (tests read its decoration).
const Key lyricsLineFillKey = ValueKey('lyrics-line-fill');

/// The plain list: the sung line has a fill behind it and grows a little.
class ListLyricsLook extends LyricsStyleLook {
  const ListLyricsLook();

  /// Opacity of the next lines on the card.
  double get deckNextAlpha => 0.4;

  /// The pressable area, the fill behind the current line and its slight
  /// growth.
  @override
  Widget row(BuildContext context, LyricsRowParts parts) {
    final l10n = AppLocalizations.of(context);
    final centered = parts.align == LyricsAlign.center;
    final isCurrent = parts.phase == LyricPhase.current;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x1),
      child: RepaintBoundary(
        child: Semantics(
          button: true,
          selected: isCurrent,
          onTapHint: l10n.lyricsSeekHint(formatClock(parts.line.time)),
          child: InkWell(
            onTap: parts.onTap,
            borderRadius: KRadius.md,
            // The padding is on every line, only the fill colour changes, so
            // a line keeps its height when it becomes current. The ink
            // (hover, press) paints under this translucent fill.
            child: AnimatedContainer(
              key: lyricsLineFillKey,
              duration: parts.duration,
              curve: KMotion.lyricStepCurve,
              padding: const EdgeInsets.symmetric(
                horizontal: lyricsLineInset,
                vertical: KSpace.x2,
              ),
              decoration: BoxDecoration(
                borderRadius: KRadius.md,
                color: onSurface.withValues(alpha: isCurrent ? _fillAlpha : 0),
              ),
              child: AnimatedScale(
                scale: isCurrent ? _currentScale : 1,
                alignment: centered ? Alignment.center : Alignment.centerLeft,
                duration: parts.duration,
                curve: KMotion.lyricStepCurve,
                child: parts.words(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// What stands for the sung line on the card while there are no words, in
  /// the accent given; null shows the gap mark.
  Widget Function(Color accent)? deckGap(LyricsDeckCard card) => null;

  /// The sung line, then as many next lines, dimmed, as there is room for.
  @override
  Widget deckBody(BuildContext context, LyricsDeckCard card) {
    const main = SungLineRow.line;
    final room = card.room;
    final others = deckOthersHeight(context, card);
    final mainLines = others + 2 * main.heightIn(context) <= room ? 2 : 1;
    final drawn = card.replace ? card.translated : card.original;
    // The next lines go by what the sung one really takes.
    final taken = drawn == null
        ? 1
        : main.linesIn(
            context,
            drawn,
            width: card.width,
            maxLines: mainLines,
            locale: card.replace ? null : card.locale,
          );
    final left =
        room - others - taken * main.heightIn(context) - KSpace.x1 + 1e-6;
    final next = card.lines
        .skip(card.index + 1)
        .where((l) => !l.isGap)
        .take(math.max(0, left ~/ SungLineRow.deckNext.heightIn(context)))
        .toList();
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...deckSungRows(
          context,
          card,
          mainLines: mainLines,
          veils: veils,
          gap: deckGap(card),
        ),
        if (next.isNotEmpty) const SizedBox(height: KSpace.x1),
        for (final l in next)
          SungLineRow.deckNext.deckText(
            context,
            l.text,
            color: scheme.onSurface.withValues(alpha: deckNextAlpha),
            locale: card.locale,
          ),
      ],
    );
  }
}
