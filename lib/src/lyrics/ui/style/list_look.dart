import 'package:flutter/foundation.dart' show protected;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../domain/lyrics_display_prefs.dart';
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
  const ListLyricsLook({this.align});

  /// Of a skin; null leaves the setting.
  final LyricsSkinAlign? align;

  @override
  LyricsAlign aligned(LyricsAlign set) => lyricsSkinAlign(align, set);

  @override
  bool get deckWords => true;

  /// The pressable area, the fill behind the current line and its slight
  /// growth.
  @override
  Widget row(BuildContext context, LyricsRowParts parts) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return markedRow(
      context,
      parts,
      radius: KRadius.md,
      decoration: BoxDecoration(
        borderRadius: KRadius.md,
        color: onSurface.withValues(
          alpha: parts.phase == LyricPhase.current ? _fillAlpha : 0,
        ),
      ),
      words: parts.words(context),
    );
  }

  /// A row of the list: [words] on the [decoration] that marks the sung line,
  /// pressed within [radius].
  @protected
  Widget markedRow(
    BuildContext context,
    LyricsRowParts parts, {
    required BoxDecoration decoration,
    required Widget words,
    BorderRadius? radius,
    bool hides = false,
    bool shown = true,
    EdgeInsets padding = const EdgeInsets.symmetric(
      horizontal: lyricsLineInset,
      vertical: KSpace.x2,
    ),
  }) {
    final l10n = AppLocalizations.of(context);
    final centered = parts.align == LyricsAlign.center;
    final isCurrent = parts.phase == LyricPhase.current;
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x1),
      child: RepaintBoundary(
        child: Semantics(
          button: true,
          selected: isCurrent,
          onTapHint: l10n.lyricsSeekHint(formatClock(parts.line.time)),
          // A line that can go out of sight keeps its tap for a screen reader.
          onTap: hides ? parts.onTap : null,
          child: InkWell(
            onTap: shown ? parts.onTap : null,
            excludeFromSemantics: hides,
            borderRadius: radius,
            // The padding is on every line, only the fill colour changes, so
            // a line keeps its height when it becomes current. The ink
            // (hover, press) paints under this translucent fill.
            child: AnimatedContainer(
              key: lyricsLineFillKey,
              duration: parts.duration,
              curve: KMotion.lyricStepCurve,
              padding: padding,
              decoration: decoration,
              child: AnimatedScale(
                scale: isCurrent ? _currentScale : 1,
                alignment: centered ? Alignment.center : Alignment.centerLeft,
                duration: parts.duration,
                curve: KMotion.lyricStepCurve,
                child: words,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
