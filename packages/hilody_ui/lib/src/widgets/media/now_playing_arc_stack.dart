import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import '../player_panel/k_panel_fade.dart';
import 'arc_geometry.dart';
import 'now_playing_arc_cover.dart';
import 'now_playing_arc_layout.dart';
import 'now_playing_bleed.dart';

/// The pieces of the round cover kind; [NowPlayingScrollPage] places them.
/// [text] is the title, artist and format line, [textHeight] high; [controls]
/// the transport and sound bar, [controlsHeight] high.
class NowPlayingArcParts {
  const NowPlayingArcParts({
    required this.textHeight,
    required this.controlsHeight,
    required this.text,
    required this.block,
    required this.column,
    required this.controls,
    required this.bar,
    this.coverFlying,
    this.panelProgress,
  });

  final double textHeight;
  final double controlsHeight;
  final Widget text;

  /// The lyrics over the title, as high as the page's line under the title.
  final Widget block;

  /// The icons on the right, 48 wide.
  final Widget column;
  final Widget controls;

  /// The bent seek bar in a box of the cover's width; it reports how far out
  /// it is.
  final Widget Function(
    BuildContext context,
    ArcGeometry geometry,
    ValueChanged<double> onOut,
  )
  bar;

  /// Set while a flight draws the cover: its shadow and rim go with it.
  final ValueListenable<bool>? coverFlying;

  /// The panel's value, by which the bar fades in the first and last stretch.
  final ValueListenable<double>? panelProgress;

  NowPlayingArcNeeds get needs => (text: textHeight, controls: controlsHeight);
}

/// The cover with its round edge, the text and the column beside it, and on
/// top the bent bar, in a box that ends where the controls begin. The text
/// moves down with the bar, without rebuilding the page; with reduced motion
/// it stands where it gives the bar room.
class NowPlayingArcStack extends StatefulWidget {
  const NowPlayingArcStack({
    super.key,
    required this.place,
    required this.topInset,
    required this.parts,
    required this.cover,
    required this.block,
    this.scrim,
  });

  final NowPlayingArcPlace place;
  final double topInset;
  final NowPlayingArcParts parts;

  /// The cover, below a [NowPlayingBleed] that carries the round edge.
  final Widget Function(BuildContext context) cover;

  /// The lyrics block over the title, or nothing.
  final Widget? block;

  /// The colour shading the status bar over the picture; null draws none.
  final Color? scrim;

  @override
  State<NowPlayingArcStack> createState() => _NowPlayingArcStackState();
}

class _NowPlayingArcStackState extends State<NowPlayingArcStack> {
  final _out = ValueNotifier(0.0);

  @override
  void dispose() {
    _out.dispose();
    super.dispose();
  }

  Widget _unlessFlying(Widget child) {
    final flying = widget.parts.coverFlying;
    if (flying == null) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: flying,
      builder: (context, flying, child) =>
          Visibility(visible: !flying, child: child!),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final place = widget.place;
    final parts = widget.parts;
    final geometry = place.geometry;
    final still = MediaQuery.disableAnimationsOf(context);
    final scrim = widget.scrim;
    Widget overCover(Widget child) => Positioned(
      top: 0,
      left: 0,
      width: geometry.width,
      height: geometry.coverHeight,
      child: child,
    );
    return SizedBox(
      height: place.controlsTop,
      width: double.infinity,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          overCover(
            _unlessFlying(
              IgnorePointer(
                child: CustomPaint(
                  painter: ArcCoverShadowPainter(
                    geometry,
                    Theme.of(context).colorScheme.shadow,
                  ),
                ),
              ),
            ),
          ),
          overCover(
            ClipPath(
              clipper: ArcCoverClipper(geometry),
              child: NowPlayingBleed(
                height: geometry.coverHeight,
                topInset: widget.topInset,
                arc: geometry,
                child: Builder(builder: widget.cover),
              ),
            ),
          ),
          overCover(
            _unlessFlying(
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(painter: ArcRimPainter(geometry)),
                ),
              ),
            ),
          ),
          if (scrim != null && widget.topInset > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: widget.topInset * 2,
              child: _unlessFlying(KStatusScrim(color: scrim)),
            ),
          Positioned(
            top: place.textTop,
            left: KSpace.x6,
            width: nowPlayingArcTextWidth(geometry.width),
            // Its own layer: moving it leaves the cover's clip and shadow as
            // they are painted.
            child: RepaintBoundary(
              // The box covers both places of the text, or the moved one takes
              // no taps.
              child: Padding(
                padding: const EdgeInsets.only(bottom: nowPlayingArcBarOut),
                child: ValueListenableBuilder<double>(
                  valueListenable: _out,
                  builder: (context, out, child) => Transform.translate(
                    offset: Offset(0, nowPlayingArcBarOut * (still ? 1 : out)),
                    child: child,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ?widget.block,
                      SizedBox(
                        height: widget.block == null ? KSpace.x4 : KSpace.x2,
                      ),
                      parts.text,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            width: geometry.width,
            height: geometry.barHeight,
            child: KPanelFade(
              progress: parts.panelProgress,
              fadeInStart: 1 - arcRimSpan,
              fadeOutEnd: 1 + arcRimSpan,
              child: parts.bar(context, geometry, (out) => _out.value = out),
            ),
          ),
          Positioned(
            top: place.columnTop,
            right: nowPlayingArcColumnRight,
            width: nowPlayingArcColumnWidth,
            // After the bar, so that a screen reader finds the buttons over it.
            // Read as one group, its four buttons together.
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              child: parts.column,
            ),
          ),
        ],
      ),
    );
  }
}
