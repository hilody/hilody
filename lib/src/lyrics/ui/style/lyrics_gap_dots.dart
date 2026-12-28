import 'dart:math' as math;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/lyrics_display_prefs.dart';
import 'chat_row.dart' show ChatGapContent;
import 'lyrics_style_look.dart';

/// A wordless stretch as three dots that count down to [end]; a null [end] has
/// nothing to count to and stays empty. One height in every case, so no row
/// moves when the seconds go.
class LyricsGapDots extends StatelessWidget {
  const LyricsGapDots({super.key, required this.parts, required this.end});

  final LyricsRowParts parts;
  final Duration? end;

  /// The seconds are a row of text, which large text makes taller than the
  /// dots.
  double _height(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
        text: AppLocalizations.of(context).lyricsChatGapLeft(0),
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return math.max(KSpace.x6, height);
  }

  @override
  Widget build(BuildContext context) {
    final end = this.end;
    return Semantics(
      label: AppLocalizations.of(context).lyricsGapLabel,
      child: SizedBox(
        height: _height(context),
        child: Align(
          alignment: parts.align == LyricsAlign.center
              ? Alignment.center
              : Alignment.centerLeft,
          child: end == null
              ? null
              : ChatGapContent(end: end, line: parts.line, phase: parts.phase),
        ),
      ),
    );
  }
}
