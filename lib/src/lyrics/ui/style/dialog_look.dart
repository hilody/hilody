import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/lyric_stanzas.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../lyric_clock.dart';
import '../deck_ground.dart' show deckGroundCorners, deckGroundKey;
import 'code_art.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import 'deck_dialog.dart';
import 'dialog_log_row.dart';
import 'dialog_skin.dart';
import 'dialog_skin_art.dart';
import 'dialog_stage.dart';
import 'dialog_still.dart';
import 'lyrics_skin_paint.dart';
import 'lyrics_style_look.dart';

/// The clock of a sliding scene.
const LyricRange _wholeSong = (from: Duration.zero, to: Duration(days: 1));

/// Where the sung line stands in the log.
const double _anchor = 0.55;

/// Size of the words of a log row, against the line size.
const double _logScale = 0.6;

/// The lyrics as the dialog of a game: the sung line in a box at the foot, the
/// whole song in a log behind it. The log is the list of the view, always laid
/// out as a log so that opening it moves nothing; it is open while the user has
/// the scroll.
class DialogLyricsLook extends LyricsStyleLook {
  DialogLyricsLook(this.lines, {LyricsSpec? skin})
    : drawing = DialogDrawing.of(skin);

  final DialogDrawing drawing;

  final List<LyricLine> lines;
  late final List<Duration?> ends = lyricLineEnds(lines);

  /// Whether the log is open, as the view last told.
  ValueListenable<bool> _open = const AlwaysStoppedAnimation(false);

  /// The line in the box that turns pages, else null.
  int? pagedLine;

  int shown(int active) => lyricShownLine(lines, ends, active);

  bool _hidden(int index) =>
      lines[index].isGap && !lyricGapShown(lines, ends, index);

  @override
  double anchor({required bool replies}) => _anchor;

  @override
  bool get showsCover => true;

  @override
  bool get alignsLeft => true;

  @override
  bool get hints => true;

  @override
  bool get locates => false;

  @override
  double listPadding(double side, {required bool centered}) => 0;

  @override
  double get wordScale => _logScale;

  @override
  double rowExtra(TextScaler scaler, {required bool centered}) => 2 * KSpace.x2;

  @override
  double extent(int? index, double line, TextScaler scaler) {
    // Any other answer here is taken as the height of every row.
    if (index == null) return 0;
    return _hidden(index) ? 0 : line;
  }

  /// The log closes by itself; not under a screen reader, which reads it line
  /// by line.
  @override
  Duration? autoReturn(BuildContext context, Duration? set) =>
      MediaQuery.accessibleNavigationOf(context)
      ? null
      : set ?? LyricsAutoReturn.s5.delay;

  @override
  bool clocksStill(int index) => index == pagedLine;

  /// A sliding scene follows the song from end to end.
  @override
  bool get clocksEveryLine => drawing.drifts;

  @override
  LyricRange? clockRange(int index, LyricRange? words) =>
      drawing.drifts ? _wholeSong : words;

  @override
  LyricRange? get introRange => drawing.drifts ? _wholeSong : null;

  @override
  Widget row(BuildContext context, LyricsRowParts parts) => DialogLogRow(
    parts: parts,
    open: _open,
    shown: shown,
    hidden: _hidden(parts.index),
    drawing: drawing,
  );

  @override
  Widget frame(LyricsStage stage, Widget Function(double height) list) {
    _open = stage.paused;
    return _skinned(DialogStage(look: this, stage: stage, list: list));
  }

  @override
  int deckLine(int index) => shown(index);

  /// The box says who speaks: the card needs no name of its own.
  @override
  bool get deckLabelled => false;

  /// Its pages turn with the voice.
  @override
  bool get deckClocksStill => true;

  @override
  Widget deckBody(BuildContext context, LyricsDeckCard card) =>
      _skinned(DialogDeck(look: this, card: card), scene: false);

  /// A skin's box and its scene, standing still.
  @override
  Widget deckGround(Widget page) => drawing.skin == null
      ? page
      : _skinned(
          Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: deckGroundCorners,
                  child: Builder(
                    builder: (context) => drawing.spec.scene.isEmpty
                        ? ColoredBox(
                            key: deckGroundKey,
                            color: Theme.of(context).colorScheme.surface,
                          )
                        : DialogSkinScene(
                            key: deckGroundKey,
                            layers: drawing.spec.scene,
                            clock: null,
                          ),
                  ),
                ),
              ),
              KPageGround.covered(child: page),
            ],
          ),
        );

  @override
  Widget stillPicture(Widget lines) => drawing.spec == const LyricsDialog()
      ? lines
      : drawing.themed(
          lyricsSkinFace(
            drawing.skin,
            DialogStill(drawing: drawing, line: _sample),
          ),
        );

  String get _sample {
    final words = [
      for (final line in lines)
        if (!line.isGap) line.text,
    ];
    return words.isEmpty ? '' : words[words.length ~/ 2];
  }

  /// [child] on the colours of the skin, with its pictures decoded.
  Widget _skinned(Widget child, {bool scene = true}) {
    if (drawing.skin == null) return child;
    return drawing.themed(
      Builder(
        builder: (context) {
          // The scene is drawn larger over a tall area; no area is taller than
          // the display.
          final display = View.of(context).display;
          final grow = math.max(
            1.0,
            display.size.longestSide /
                display.devicePixelRatio /
                dialogTileHeight,
          );
          final art = drawing.art(Theme.of(context).brightness, grow: grow);
          return CodeArt(
            skin: drawing.skin,
            art: scene
                ? art
                : [
                    for (final request in art)
                      if (request.full) request,
                  ],
            strict: true,
            child: child,
          );
        },
      ),
    );
  }
}
