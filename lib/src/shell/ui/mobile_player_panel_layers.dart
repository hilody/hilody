import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Test keys for the panel motion transforms and fading mini progress line.
const panelMiniProgressLineKey = ValueKey('panel-mini-progress-line');
const panelPageBehindScaleKey = ValueKey('panel-page-behind-scale');
const panelBottomBarSlideKey = ValueKey('panel-bottom-bar-slide');

/// The clipped, translated Now Playing surface and its ground veil, which looks
/// like the card or pill it grows from.
/// [child] is laid out once at full size and wrapped in a [RepaintBoundary] so
/// moving the panel never rebuilds, lays out or repaints the page.
class PanelSurfaceLayer extends StatelessWidget {
  const PanelSurfaceLayer({
    super.key,
    required this.animation,
    required this.geometry,
    required this.settled,
    required this.tint,
    this.miniProgressLine,
    this.miniProgressHeight = 0,
    required this.child,
  });

  final ValueListenable<double> animation;
  final KPanelGeometry Function() geometry;
  final bool settled;

  /// The colours of the card or pill the veil continues.
  final KFloatingTint tint;
  final Widget? miniProgressLine;
  final double miniProgressHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final veilColor = Theme.of(context).colorScheme.surfaceContainerHigh;
    final page = IgnorePointer(ignoring: !settled, child: child);
    return Positioned.fill(
      child: AnimatedBuilder(
        animation: animation,
        child: page,
        builder: (context, content) {
          final v = animation.value;
          final geom = geometry();
          final rect = geom.rectAt(v);
          final radius = geom.radiusAt(v);
          final veil = geom.veilAlphaAt(v);
          final miniLineOpacity = (1.0 - v).clamp(0.0, 1.0);
          return ClipRRect(
            clipper: _PanelRRectClipper(
              RRect.fromRectAndRadius(rect, Radius.circular(radius)),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Transform.translate(
                  offset: Offset(0, rect.top),
                  child: content,
                ),
                if (veil > 0)
                  Positioned.fromRect(
                    rect: rect,
                    child: IgnorePointer(
                      child: CoverTintBackground(
                        palette: tint.palette,
                        loading: tint.loading,
                        strength: KFloatingBlock.tintStrength,
                        base: veilColor,
                        blendedAlpha: veil,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                if (miniProgressLine != null && !settled)
                  Positioned(
                    left: rect.left,
                    top: rect.bottom - miniProgressHeight,
                    width: rect.width,
                    height: miniProgressHeight,
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: Opacity(
                          key: panelMiniProgressLineKey,
                          opacity: miniLineOpacity,
                          child: miniProgressLine,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Full-rect drag layer mounted only while the panel is moving (not settled).
/// Takes vertical drags anywhere on the panel rect (including the status bar
/// strip) and blocks taps from reaching the moving page or the card beneath.
class PanelDragLayer extends StatelessWidget {
  const PanelDragLayer({
    super.key,
    required this.animation,
    required this.geometry,
    required this.onStart,
  });

  final ValueListenable<double> animation;
  final KPanelGeometry Function() geometry;
  final KPullDrag Function() onStart;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: KPullArea(onStart: onStart, child: const SizedBox.expand()),
      builder: (context, area) {
        final rect = geometry().rectAt(animation.value);
        return Positioned.fromRect(rect: rect, child: area!);
      },
    );
  }
}

/// Cuts what flies to the panel's shape. A piece the pill lacks fades in where
/// the page has it, which is outside the panel while that is still small.
class PanelFlightClip extends StatelessWidget {
  const PanelFlightClip({
    super.key,
    required this.animation,
    required this.geometry,
    required this.child,
  });

  final ValueListenable<double> animation;
  final KPanelGeometry Function() geometry;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final shape = geometry();
      final v = animation.value;
      return ClipRRect(
        clipper: _PanelRRectClipper(
          RRect.fromRectAndRadius(
            shape.rectAt(v),
            Radius.circular(shape.radiusAt(v)),
          ),
        ),
        child: child,
      );
    },
  );
}

class _PanelRRectClipper extends CustomClipper<RRect> {
  const _PanelRRectClipper(this.rrect);

  final RRect rrect;

  @override
  RRect getClip(Size size) => rrect;

  @override
  bool shouldReclip(_PanelRRectClipper oldClipper) => oldClipper.rrect != rrect;
}
