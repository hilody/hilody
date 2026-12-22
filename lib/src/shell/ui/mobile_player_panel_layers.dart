import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Test keys for the panel motion transforms and fading mini progress line.
const panelMiniProgressLineKey = ValueKey('panel-mini-progress-line');
const panelPageBehindScaleKey = ValueKey('panel-page-behind-scale');
const panelBottomBarSlideKey = ValueKey('panel-bottom-bar-slide');

/// The covered shell layer behind the mobile player panel. Keeps the exact
/// same widgets in the tree across every panel state so pages keep their state,
/// while disabling heroes while the panel is up and taking the layer offstage
/// (no paint, tickers, focus or semantics) once settled open.
class PanelCoveredLayer extends StatelessWidget {
  const PanelCoveredLayer({
    super.key,
    required this.up,
    required this.covered,
    this.showsAround = false,
    required this.child,
  });

  final bool up;
  final bool covered;

  /// What covers this layer is narrower than the window: keep it painted
  /// (still without focus, semantics and tickers).
  final bool showsAround;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return HeroMode(
      enabled: !up,
      child: Offstage(
        offstage: covered && !showsAround,
        child: TickerMode(
          enabled: !covered,
          child: ExcludeFocus(
            excluding: covered,
            child: ExcludeSemantics(excluding: covered, child: child),
          ),
        ),
      ),
    );
  }
}

/// The clipped, translated Now Playing surface and its solid ground veil.
/// [child] is laid out once at full size and wrapped in a [RepaintBoundary] so
/// moving the panel never rebuilds, lays out or repaints the page.
class PanelSurfaceLayer extends StatelessWidget {
  const PanelSurfaceLayer({
    super.key,
    required this.animation,
    required this.geometry,
    required this.settled,
    this.miniProgressLine,
    this.miniProgressHeight = 0,
    required this.child,
  });

  final ValueListenable<double> animation;
  final KPanelGeometry Function() geometry;
  final bool settled;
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
                      child: ColoredBox(
                        color: veilColor.withValues(alpha: veil),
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

class _PanelRRectClipper extends CustomClipper<RRect> {
  const _PanelRRectClipper(this.rrect);

  final RRect rrect;

  @override
  RRect getClip(Size size) => rrect;

  @override
  bool shouldReclip(_PanelRRectClipper oldClipper) => oldClipper.rrect != rrect;
}
