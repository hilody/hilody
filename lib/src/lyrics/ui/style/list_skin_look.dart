import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../plugins/domain/package/lyrics_list_read.dart'
    show codeSideContrast, codeTextContrast;
import '../../domain/lyric_hops.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../deck_ground.dart' show deckGroundCorners;
import '../lyric_clock.dart' show LyricRange;
import '../lyrics_text_styles.dart' show LyricsDimFloor;
import 'bounce_ball.dart';
import 'code_art.dart';
import 'code_ground.dart';
import 'code_skin.dart';
import 'list_look.dart';
import 'lyrics_gap_dots.dart';
import 'lyrics_skin_paint.dart';
import 'lyric_rows.dart';
import 'lyrics_style_look.dart';
import 'lyrics_word_mark.dart';
import 'lyrics_word_paint.dart';

const double _barWidth = 3;

/// How a line goes out of sight or back under the user's scroll, and how the
/// sung one comes in.
const Duration _goOut = Duration(milliseconds: 150);
const Duration _comeIn = Duration(milliseconds: 300);

/// Of the words' colour behind the sung line, when the skin names no colour.
const double _fillAlpha = 0.08;

/// The opacity [colour] of the skin needs to read as a side word on its ground.
double _faintest(CodePalette palette, Color colour) =>
    skinOpacity(colour, palette.measured, from: 0, least: codeSideContrast);

/// The plain list with what a `list` skin declares; what it says nothing of
/// stays as the list draws it.
class ListSkinLook extends ListLyricsLook {
  ListSkinLook(this.lines, this.skin)
    : drawing = CodeDrawing.of(skin),
      super(align: skin.align);

  final List<LyricLine> lines;
  final LyricsSpec skin;

  /// Its ground, texture and colours, read as a typed skin's are.
  final CodeDrawing drawing;

  @override
  bool get marksWord => drawing.list.activeWord != null;

  @override
  KSweepMark? wordMark(
    ColorScheme scheme,
    double unsung, {
    required List<Color> grounds,
    bool onLine = false,
    Color? words,
  }) {
    final palette = drawing.palette(scheme);
    // A ground of the skin's own hides the page's.
    final under = palette?.measured ?? grounds;
    final fill = _mark == CodeActiveLine.none
        ? null
        : palette != null
        ? _fill(palette)
        : onLine
        ? scheme.onSurface.withValues(alpha: _fillAlpha)
        : null;
    return lyricsWordMark(
      drawing.list.activeWord,
      scheme,
      text: palette?.text ?? words ?? scheme.onSurface,
      accent: palette?.accent ?? scheme.primary,
      grounds: [
        ...under,
        if (fill != null)
          for (final ground in under) Color.alphaBlend(fill, ground),
      ],
      unsung: this.unsung(unsung, scheme),
    );
  }

  bool get _bounces => drawing.list.reveal == LyricsReveal.bounce;

  @override
  double get rowHeight => _bounces ? 1.6 : 1.3;

  @override
  bool get lightsWholeWords => _bounces;

  late final LyricHops _hops = LyricHops(lines);
  Map<int, BuildContext> _built = const {};

  /// Lines whose large words are a translation, which has no times.
  final Set<int> _replaced = {};

  /// Counts the rows built: one may move or lose the words the ball stands on
  /// while another row holds the ball, and no tick of a paused clock.
  final ValueNotifier<int> _rowsBuilt = ValueNotifier(0);

  // The ball flies on to the first word of the next line, after the last word
  // of this one.
  @override
  LyricRange? clockRange(int index, LyricRange? words) {
    if (!_bounces) return words;
    if (words == null) return _fallRange(index);
    final from = lines[index].time;
    final next = index + 1 < lines.length ? lines[index + 1].time : null;
    return (
      from: from < words.from ? from : words.from,
      to: next != null && next > words.to ? next : words.to,
    );
  }

  @override
  LyricRange? get introRange => _bounces ? _fallRange(-1) : null;

  /// The fall onto the first word the ball comes to after line [active].
  LyricRange? _fallRange(int active) {
    final next = ballLine(lines, active);
    if (next == null) return null;
    final first = lines[next].words.first.start;
    return (from: first - ballFall, to: first);
  }

  @override
  bool get deckBounces => _bounces;

  @override
  LyricRange? deckSpan(int index, LyricRange? words) =>
      _bounces ? clockRange(index, words) : null;

  @override
  Widget deckSung(
    BuildContext context, {
    required int index,
    required ValueListenable<Duration>? clock,
    required Color accent,
    required Widget child,
  }) {
    final built = <int, BuildContext>{};
    return BounceBall(
      hops: LyricHops.alone(lines, index),
      built: built,
      clock: clock,
      color: drawing.palette(Theme.of(context).colorScheme)?.accent ?? accent,
      pill: _pill,
      picture: _picture(context),
      child: Builder(
        builder: (context) {
          built[index] = context;
          return child;
        },
      ),
    );
  }

  bool get _pill => drawing.list.activeWord?.mark == LyricsWordMark.pill;

  ui.Image? _picture(BuildContext context) =>
      CodeArtScope.of(context, drawing.list.ballImage);

  @override
  Widget? under(LyricsOverParts parts) {
    if (_bounces) _built = parts.built;
    return null;
  }

  // The word being sung changes with animations off too.
  @override
  bool clocksStill(int index) =>
      (_bounces || drawing.list.activeWord != null) &&
      index >= 0 &&
      index < lines.length &&
      lines[index].words.isNotEmpty;

  @override
  bool get deckClocksStill => _bounces || drawing.list.activeWord != null;

  @override
  double unsung(double place, ColorScheme scheme) {
    final palette = drawing.palette(scheme);
    if (palette == null) return place;
    final fill = _mark == CodeActiveLine.none ? null : _fill(palette);
    return skinOpacity(
      palette.text,
      [
        ...palette.measured,
        if (fill != null)
          for (final ground in palette.measured) Color.alphaBlend(fill, ground),
      ],
      from: place,
      least: codeTextContrast,
    );
  }

  CodeActiveLine get _mark => drawing.list.activeLine;

  /// Behind the sung line: the colour the skin names, else a wash of its words'
  /// colour, thinned until the words and the added rows still read on it.
  Color _fill(CodePalette palette) {
    if (palette.line case final line?) return line;
    var alpha = _fillAlpha;
    while (alpha > 0 &&
        !palette.measured.every((ground) {
          final washed = Color.alphaBlend(
            palette.text.withValues(alpha: alpha),
            ground,
          );
          return [
            palette.text,
            palette.comment,
          ].every((words) => contrastRatio(words, washed) >= codeTextContrast);
        })) {
      alpha -= .01;
    }
    return palette.text.withValues(alpha: math.max(alpha, 0));
  }

  /// A bar across the whole list, not a rounded fill within its margins.
  bool get _wide =>
      _mark == CodeActiveLine.band || _mark == CodeActiveLine.fade;

  // On the skin's ground the sung line is of the colour of its words; over the
  // app's, of the skin's primary held to what reads.
  @override
  Color? deckInk(ColorScheme scheme) => drawing.palette(scheme)?.text;

  @override
  Color? deckSeed(ColorScheme scheme) =>
      drawing.palette(scheme) == null ? lyricsSkinPrimary(skin, scheme) : null;

  @override
  bool get deckHidesSung => _hidesSung;

  @override
  bool get deckHidesNext => _hidesNext;

  @override
  Shadow? wordsGlow(ColorScheme scheme) => drawing.list.glow <= 0
      ? null
      : Shadow(
          color: (drawing.palette(scheme)?.accent ?? scheme.primary).withValues(
            alpha: .6,
          ),
          blurRadius: drawing.list.glow * 2,
        );

  /// The space beside the words of a wide row, as the area last asked for it.
  double _side = lyricsLineInset;

  @override
  double listPadding(double side, {required bool centered}) {
    if (!_wide) return super.listPadding(side, centered: centered);
    _side = math.max(side, lyricsLineInset);
    return 0;
  }

  @override
  double get creditInset => _wide ? _side : 0;

  ValueListenable<KLocateSide>? _browsing;

  bool get _hidesSung => drawing.list.past == LyricsOtherLines.hide;
  bool get _hidesNext => drawing.list.upcoming == LyricsOtherLines.hide;

  bool get _hides => _hidesSung || _hidesNext;
  bool get _dots => drawing.list.gap == LyricsGap.dots;

  late final List<LyricRow> _rows = lyricRows(lines);

  // A row has to know it is sung to go out of sight, and its dots to fill.
  @override
  bool get marksPast => _hides || _dots;

  @override
  void attach({
    required ValueListenable<int> active,
    required Listenable scroll,
    required ValueListenable<Duration>? clock,
    required ValueListenable<KLocateSide> browsing,
    required VoidCallback follow,
  }) => _browsing = browsing;

  @override
  Widget row(BuildContext context, LyricsRowParts parts) {
    final theme = Theme.of(context);
    final palette = drawing.palette(theme.colorScheme);
    final dots = _dots && parts.line.isGap;
    // A stretch with nothing to count shows nothing, not even its mark.
    final current =
        parts.phase == LyricPhase.current &&
        !(dots && _rows[parts.index].gapEnd == null);
    final fill = palette == null
        ? theme.colorScheme.onSurface.withValues(alpha: _fillAlpha)
        : _fill(palette);
    final accent = palette?.accent ?? theme.colorScheme.primary;
    final clear = fill.withValues(alpha: 0);
    final centered = parts.align == LyricsAlign.center;
    // Centred words have no left edge for a bar to run along.
    final barred = _wide && !centered;
    final decoration = switch (_mark) {
      CodeActiveLine.fill => BoxDecoration(
        borderRadius: KRadius.md,
        color: current ? fill : clear,
      ),
      CodeActiveLine.marker || CodeActiveLine.none => const BoxDecoration(),
      CodeActiveLine.band || CodeActiveLine.fade => BoxDecoration(
        color: _mark == CodeActiveLine.band ? (current ? fill : clear) : null,
        gradient: _mark == CodeActiveLine.fade
            ? LinearGradient(
                colors: [if (centered) clear, current ? fill : clear, clear],
              )
            : null,
        // On every row, so the words stay where they are.
        border: barred
            ? Border(
                left: BorderSide(
                  color: current ? accent : accent.withValues(alpha: 0),
                  width: _barWidth,
                ),
              )
            : null,
      ),
    };

    Widget words = Builder(
      builder: dots
          ? (_) => LyricsGapDots(parts: parts, end: _rows[parts.index].gapEnd)
          : parts.words,
    );
    final marker = _mark == CodeActiveLine.marker;
    final glow = wordsGlow(theme.colorScheme);
    if (marker || glow != null) {
      words = LyricsWordPaint(
        behind: !marker
            ? null
            : current
            ? fill
            : clear,
        glow: glow,
        child: words,
      );
    }
    if (palette != null || dots) {
      words = _floored(theme, palette, parts, words);
    }
    // Room for the ball above the readings, which would else meet the line
    // before.
    if (_bounces && parts.ruby) {
      words = Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.textScalerOf(context).scale(parts.size) * .39,
        ),
        child: words,
      );
    }
    Widget rowWith(Widget words, {bool hides = false, bool shown = true}) =>
        markedRow(
          context,
          parts,
          radius: _wide ? null : KRadius.md,
          decoration: decoration,
          padding: _wide
              ? EdgeInsets.fromLTRB(
                  // The bar adds its own width.
                  barred ? _side - _barWidth : _side,
                  KSpace.x2,
                  _side,
                  KSpace.x2,
                )
              : const EdgeInsets.symmetric(
                  horizontal: lyricsLineInset,
                  vertical: KSpace.x2,
                ),
          words: words,
          hides: hides,
          shown: shown,
        );

    // A translation shown in place of the words has no times of its own.
    final replaced =
        parts.translation?.replace == true && parts.translation?.text != null;
    replaced ? _replaced.add(parts.index) : _replaced.remove(parts.index);
    if (_bounces) _rowsBuilt.value++;
    // A still picture is never attached, and shows the ball all the same.
    final still = _browsing == null;
    final picture = _bounces ? _picture(context) : null;
    final bouncing =
        !replaced && (still || !MediaQuery.disableAnimationsOf(context));
    // Outside what fades a hidden line, so the ball shows on it.
    Widget balled(Widget words) => !_bounces
        ? words
        : BounceBall(
            hops: _hops,
            built: still ? {parts.index: context} : _built,
            row: (line: parts.index, active: parts.active),
            clock: bouncing ? parts.clock : null,
            color: accent,
            pill: _pill,
            over: _mark == CodeActiveLine.marker,
            skip: _replaced,
            rows: _rowsBuilt,
            picture: picture,
            child: words,
          );

    if (!_hides) return rowWith(balled(words));
    final hidden = switch (parts.phase) {
      LyricPhase.past => _hidesSung,
      LyricPhase.upcoming => _hidesNext,
      LyricPhase.current => false,
    };
    final browsing = _browsing;
    return ListenableBuilder(
      listenable: browsing ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) {
        // Every line shows while the user scrolls.
        final browsed =
            (browsing?.value ?? KLocateSide.none) != KLocateSide.none;
        final shown = !hidden || browsed;
        return rowWith(
          balled(
            AnimatedOpacity(
              opacity: shown ? 1 : 0,
              duration: parts.duration == Duration.zero
                  ? Duration.zero
                  : shown && !browsed
                  ? _comeIn
                  : _goOut,
              // Flutter drops what is not painted from the screen reader.
              alwaysIncludeSemantics: true,
              child: words,
            ),
          ),
          hides: true,
          shown: shown,
        );
      },
    );
  }

  /// [words] with their faint ones, and the rows added to them, held to what
  /// reads on a ground of the skin's own; the dots take their ink from the
  /// same floor.
  Widget _floored(
    ThemeData theme,
    CodePalette? palette,
    LyricsRowParts parts,
    Widget words,
  ) {
    final current = parts.phase == LyricPhase.current;
    var floor = theme.extension<LyricsDimFloor>()?.alpha ?? 0;
    if (palette != null) {
      floor = math.max(floor, _faintest(palette, palette.text));
    }
    // Dots are of the colour of the row, at the opacity of its words.
    if (parts.line.isGap && _dots) {
      floor = current ? 1 : math.max(floor, parts.dim.alpha);
    }
    final comment = palette == null || current
        ? palette?.comment
        : palette.comment.withValues(
            alpha: _faintest(palette, palette.comment),
          );
    return Theme(
      data: theme.copyWith(
        extensions: [
          ...theme.extensions.values,
          LyricsDimFloor(floor, colour: comment),
        ],
      ),
      child: words,
    );
  }

  @override
  Widget backdrop(Widget view) => _art(_SkinGround(look: this, child: view));

  /// [ground] with the pictures the skin brings.
  Widget _art(Widget ground) =>
      drawing.art.isEmpty ? ground : CodeArt.of(drawing, child: ground);

  @override
  // The seconds of its dots are read through a scope.
  Widget stillPicture(Widget lines) {
    // Its pictures are handed to it, not decoded here.
    final ground = _SkinGround(look: this, child: lines);
    return _dots ? ProviderScope(child: ground) : ground;
  }

  @override
  Widget frame(LyricsStage stage, Widget Function(double height) list) =>
      backdrop(list(stage.height));

  // The deck paints the ground, to the edges of the screen.
  @override
  Widget deckStage(LyricsStage stage, Widget Function(double height) list) =>
      list(stage.height);

  @override
  Widget plainFrame(double side, Widget Function(double? end) list) =>
      backdrop(list(null));

  @override
  double wordsTop(ColorScheme scheme, bool low) =>
      drawing.palette(scheme) == null
      ? 0
      : low
      ? 4
      : 12;

  @override
  Widget deckGround(Widget page) =>
      _art(_SkinGround(look: this, corners: deckGroundCorners, child: page));
}

/// [child] on the ground of the skin, the accent of the theme turned into the
/// skin's; without a ground of its own, the accent alone over the app's.
class _SkinGround extends StatelessWidget {
  const _SkinGround({
    required this.look,
    this.corners = BorderRadius.zero,
    required this.child,
  });

  final ListSkinLook look;
  final BorderRadius corners;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = look.drawing.palette(scheme);
    if (palette == null) {
      if (lyricsSkinPrimary(look.skin, scheme) == null) return child;
      return lyricsSkinTrack(
        look.skin,
        (context, tracked) => Theme(
          data: Theme.of(context).copyWith(colorScheme: tracked),
          child: child,
        ),
      );
    }
    return CodeGround(
      drawing: look.drawing,
      corners: corners,
      child: Builder(
        builder: (context) {
          final theme = Theme.of(context);
          return Theme(
            data: theme.copyWith(
              colorScheme: theme.colorScheme.copyWith(primary: palette.accent),
              extensions: [
                ...theme.extensions.values,
                LyricsDimFloor(
                  math.max(
                    theme.extension<LyricsDimFloor>()?.alpha ?? 0,
                    _faintest(palette, palette.text),
                  ),
                  colour: palette.comment,
                ),
              ],
            ),
            child: child,
          );
        },
      ),
    );
  }
}
