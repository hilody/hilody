import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'arc_geometry.dart';
import 'now_playing_arc_layout.dart';
import 'page_ground.dart';

/// The full-bleed cover of the phone Now Playing page: how high the picture
/// is drawn from the top edge of the screen and how much of it lies under the
/// status bar. `NowPlayingScrollPage` provides it to the cover, which then
/// draws itself as this box instead of the rounded square.
class NowPlayingBleed extends InheritedWidget {
  const NowPlayingBleed({
    super.key,
    required this.height,
    required this.topInset,
    this.arc,
    required super.child,
  });

  final double height;
  final double topInset;

  /// The round edge the picture is cut to; null for the straight fade.
  final ArcGeometry? arc;

  /// Height at the foot of the picture kept free of text: the fade, or all
  /// that lies under the resting seek bar's touch band.
  double get bottomInset =>
      arc == null ? height * fade : height - nowPlayingArcCoverRoom(arc!);

  /// Share of the picture's height that fades into the page ground.
  static const double fade = 0.23;

  /// The same for a picture that fades sideways (a phone held sideways).
  static const double sideFade = 0.18;

  /// How much of the fade covers the picture at [t] (0 = where it starts,
  /// 1 = the lower edge): slow to start and to end, so no line shows there.
  static double coverage(double t) => t + 0.79 * (t * t * (3 - 2 * t) - t);

  /// The stops of a gradient that draws the fade over the lower [depth] of a
  /// picture, with the [coverage] at each.
  static List<({double stop, double coverage})> fadeStops(double depth) => [
    for (var i = 0; i <= 8; i++)
      (stop: 1 - depth * (1 - i / 8), coverage: coverage(i / 8)),
  ];

  /// Whether the full-bleed kind is drawn in a window of [window] (its own
  /// size, not reduced by the keyboard); else it looks like the square kind.
  static bool drawnIn(Size window) => window.height > window.width;

  /// [drawnIn] for the window of [context].
  static bool drawnOn(BuildContext context) =>
      drawnIn(MediaQuery.sizeOf(context));

  static NowPlayingBleed? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NowPlayingBleed>();

  @override
  bool updateShouldNotify(NowPlayingBleed old) =>
      old.height != height || old.topInset != topInset || old.arc != arc;
}

/// The page ground painted again over what lies below, so that it fades into
/// the ground: clear at the top, the ground at the bottom (with a horizontal
/// [axis]: clear at the left, the ground at the right; [solid]: the ground all
/// over). A mesh of the ground's own colours with their alpha
/// ramped: no layer of its own and no mask over the picture underneath.
class KGroundFade extends StatelessWidget {
  const KGroundFade({
    super.key,
    this.solid = false,
    this.axis = Axis.vertical,
    this.moves,
  });

  final bool solid;
  final Axis axis;

  /// Notifies when something above moves the fade without laying it out or
  /// scrolling it, such as a page being swiped.
  final Listenable? moves;

  @override
  Widget build(BuildContext context) => KPageGround.coveredOf(context)
      ? const SizedBox.shrink()
      : IgnorePointer(
          child: RepaintBoundary(
            child: _Fade(
              ground: KPageGround.maybeOf(context),
              surface: Theme.of(context).colorScheme.surface,
              scroll: Scrollable.maybeOf(context)?.position,
              moves: moves,
              solid: solid,
              axis: axis,
            ),
          ),
        );
}

class _Fade extends LeafRenderObjectWidget {
  const _Fade({
    required this.ground,
    required this.surface,
    required this.scroll,
    required this.moves,
    required this.solid,
    required this.axis,
  });

  final Axis axis;
  final KPageGroundPaint? ground;
  final Color surface;
  final Listenable? scroll;
  final Listenable? moves;
  final bool solid;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFade()..set(ground, surface, scroll, moves, solid, axis);

  @override
  void updateRenderObject(BuildContext context, _RenderFade renderObject) =>
      renderObject.set(ground, surface, scroll, moves, solid, axis);
}

class _RenderFade extends RenderBox {
  KPageGroundPaint? _ground;
  Color _surface = const Color(0x00000000);
  Listenable? _scroll;
  Listenable? _moves;
  bool _solid = false;
  Axis _axis = Axis.vertical;
  RenderPageGround? _groundBox;

  void set(
    KPageGroundPaint? ground,
    Color surface,
    Listenable? scroll,
    Listenable? moves,
    bool solid,
    Axis axis,
  ) {
    if (attached) _unlisten();
    _ground = ground;
    _surface = surface;
    _scroll = scroll;
    _moves = moves;
    _solid = solid;
    _axis = axis;
    if (attached) _listen();
    markNeedsPaint();
  }

  // Scrolling and moving carry this box over the ground without repainting it.
  void _listen() {
    _ground?.addListener(markNeedsPaint);
    _scroll?.addListener(markNeedsPaint);
    _moves?.addListener(markNeedsPaint);
  }

  void _unlisten() {
    _ground?.removeListener(markNeedsPaint);
    _scroll?.removeListener(markNeedsPaint);
    _moves?.removeListener(markNeedsPaint);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen();
    _groundBox = RenderPageGround.nearestAbove(this)?..addBar(this);
  }

  @override
  void detach() {
    _unlisten();
    _groundBox?.removeBar(this);
    _groundBox = null;
    super.detach();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    final ground = _ground;
    final placement = ground != null && ground.drawn
        ? RenderPageGround.placementOf(this, ground)
        : null;
    Color at(Offset local) {
      if (ground == null || placement == null) return _surface;
      final p = local + placement.origin;
      final w = placement.size.width, h = placement.size.height;
      // Where `pageGroundGradient` stands at this point.
      final t = ((p.dx * w + p.dy * h) / (w * w + h * h)).clamp(0.0, 1.0);
      final stops = ground.gradient.colors;
      final x = t * (stops.length - 1);
      final i = math.min(x.floor(), stops.length - 2);
      return Color.alphaBlend(
        Color.lerp(stops[i], stops[i + 1], x - i)!,
        ground.base,
      );
    }

    // Finer along the way the fade runs.
    final across = _axis == Axis.horizontal;
    final columns = across ? 16 : 8;
    final rows = across ? 8 : 16;
    final positions = Float32List((columns + 1) * (rows + 1) * 2);
    final colors = Int32List((columns + 1) * (rows + 1));
    var n = 0;
    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= columns; c++) {
        final local = Offset(size.width * c / columns, size.height * r / rows);
        positions[n * 2] = offset.dx + local.dx;
        positions[n * 2 + 1] = offset.dy + local.dy;
        colors[n] = at(local)
            .withValues(
              alpha: _solid
                  ? 1
                  : NowPlayingBleed.coverage(across ? c / columns : r / rows),
            )
            .toARGB32();
        n++;
      }
    }
    final indices = Uint16List(columns * rows * 6);
    var k = 0;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < columns; c++) {
        final a = r * (columns + 1) + c;
        final b = a + columns + 1;
        for (final v in [a, a + 1, b, a + 1, b + 1, b]) {
          indices[k++] = v;
        }
      }
    }
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      positions,
      colors: colors,
      indices: indices,
    );
    context.canvas.drawVertices(vertices, BlendMode.dst, Paint());
    vertices.dispose();
  }
}

/// The soft shade behind the status bar, over the top of the picture: [color]
/// at half strength, gone one bar height below it.
class KStatusScrim extends StatelessWidget {
  const KStatusScrim({super.key, required this.color, this.strength = 1});

  final Color color;

  /// How far the shade has come in (0 … 1).
  final double strength;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.5 * strength),
            color.withValues(alpha: 0.44 * strength),
            color.withValues(alpha: 0),
          ],
          stops: const [0, 0.375, 1],
        ),
      ),
    ),
  );
}
