import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';

/// The desktop scrollbar: always there while the list scrolls, 6 dp wide and
/// 10 dp under the pointer, thumb at least 40 dp. A [RawScrollbar], so thumb
/// drag, track click (one page) and wheel are Flutter's own; this only tells
/// [onDrag] when the thumb is held and thickens on hover.
class KFastScrollBar extends RawScrollbar {
  const KFastScrollBar({
    super.key,
    required ScrollController super.controller,
    required super.child,
    required this.onDrag,
    required this.color,
    required this.hoverColor,
    required this.heldColor,
    required EdgeInsets super.padding,
  }) : super(
         thumbVisibility: true,
         trackVisibility: true,
         thickness: restThickness,
         minThumbLength: minThumb,
         radius: const Radius.circular(restThickness / 2),
         interactive: true,
         crossAxisMargin: restInset,
         fadeDuration: Duration.zero,
       );

  static const double restThickness = 6;
  static const double hoverThickness = 10;
  static const double minThumb = 40;

  /// Gap between the thumb's outer edge and the window edge: the thumb sits
  /// centred in a 14 dp strip 2 dp from the edge, so 6 dp thin, 4 dp thick.
  static const double restInset = 6;
  static const double hoverInset = 4;

  final ValueChanged<bool> onDrag;
  final Color color;
  final Color hoverColor;
  final Color heldColor;

  /// Top and length of the thumb on a track of [track] dp for a list at
  /// [pixels] of [max] with a [viewport] on screen. One formula for the bar,
  /// its bubble and the track click.
  static ({double top, double length}) thumbSpan({
    required double pixels,
    required double max,
    required double viewport,
    required double track,
  }) {
    final length = math.min(
      track,
      math.max(minThumb, track * viewport / (viewport + max)),
    );
    final f = max <= 0 ? 0.0 : (pixels / max).clamp(0.0, 1.0);
    return (top: f * (track - length), length: length);
  }

  @override
  KFastScrollBarState createState() => KFastScrollBarState();
}

class KFastScrollBarState extends RawScrollbarState<KFastScrollBar> {
  bool _hover = false;
  bool _held = false;

  /// Thickness now (6, or 10 under the pointer or while held).
  @visibleForTesting
  double get currentThickness => _hover || _held
      ? KFastScrollBar.hoverThickness
      : KFastScrollBar.restThickness;

  /// Gap to the window edge now (6 dp, 4 dp under the pointer or while held).
  @visibleForTesting
  double get currentInset =>
      _hover || _held ? KFastScrollBar.hoverInset : KFastScrollBar.restInset;

  @override
  void updateScrollbarPainter() {
    super.updateScrollbarPainter();
    scrollbarPainter
      ..color = _held
          ? widget.heldColor
          : _hover
          ? widget.hoverColor
          : widget.color
      ..trackColor = const Color(0x00000000)
      ..trackBorderColor = const Color(0x00000000)
      ..thickness = currentThickness
      ..crossAxisMargin = currentInset;
  }

  void _set({bool? hover, bool? held}) {
    final was = _held;
    _hover = hover ?? _hover;
    _held = held ?? _held;
    updateScrollbarPainter();
    if (was != _held) widget.onDrag(_held);
  }

  @override
  void handleThumbPressStart(Offset localPosition) {
    super.handleThumbPressStart(localPosition);
    _set(held: true);
  }

  @override
  void handleThumbPressEnd(Offset localPosition, Velocity velocity) {
    super.handleThumbPressEnd(localPosition, velocity);
    _set(held: false);
  }

  /// A click on the track turns exactly one page (viewport height); Flutter's
  /// own step is 0.8 of it. Its animation starts first and is replaced here.
  @override
  void handleTrackTapDown(TapDownDetails details) {
    final p = widget.controller!.position;
    final track = p.viewportDimension - (widget.padding?.vertical ?? 0);
    final span = KFastScrollBar.thumbSpan(
      pixels: p.pixels,
      max: p.maxScrollExtent,
      viewport: p.viewportDimension,
      track: track,
    );
    final below =
        details.localPosition.dy -
            (widget.padding?.resolve(TextDirection.ltr).top ?? 0) >
        span.top;
    final from = p.pixels;
    super.handleTrackTapDown(details);
    p.moveTo(
      (from + (below ? 1 : -1) * p.viewportDimension).clamp(
        0.0,
        p.maxScrollExtent,
      ),
      duration: KMotion.duration(context, KMotion.fast),
      curve: Curves.easeInOut,
    );
  }

  // Flutter's drag-cancel path never calls handleThumbPressEnd.
  @override
  Widget build(BuildContext context) => Listener(
    onPointerUp: (_) => _set(held: false),
    onPointerCancel: (_) => _set(held: false),
    child: super.build(context),
  );

  @override
  void handleHover(PointerHoverEvent event) {
    super.handleHover(event);
    _set(
      hover: isPointerOverScrollbar(event.position, event.kind, forHover: true),
    );
  }

  @override
  void handleHoverExit(PointerExitEvent event) {
    super.handleHoverExit(event);
    _set(hover: false);
  }
}
