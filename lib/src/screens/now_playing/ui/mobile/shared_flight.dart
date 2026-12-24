import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../playback/ui/flight_source.dart';
import 'queue_strip.dart';

/// The four flying layers between any two [FlightSource] surfaces, read per
/// tick relative to [ancestor].
List<KFlightLayer> flightLayers(
  FlightSource from,
  FlightSource to, {
  required RenderObject? Function() ancestor,
  RenderObject? Function()? toAncestor,
  VoidCallback? onTapPiece,
}) {
  final destAncestor = toAncestor ?? ancestor;
  Widget tapWrap(Widget child) => onTapPiece == null
      ? child
      : GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTapPiece,
          child: child,
        );
  return [
    KFlightLayer(
      from: () => from.rectOf(FlightPiece.cover, ancestor: ancestor()),
      to: () => to.rectOf(FlightPiece.cover, ancestor: destAncestor()),
      reaches: () => from.look?.coverTurn != null || to.look?.coverTurn != null,
      fromVisible: () =>
          from.visibleRectOf(FlightPiece.cover, ancestor: ancestor()),
      toVisible: () =>
          to.visibleRectOf(FlightPiece.cover, ancestor: destAncestor()),
      builder: (context, rect, t) =>
          tapWrap(StripCover(rect: rect, t: t, from: from.look, to: to.look)),
    ),
    KFlightLayer(
      from: () => from.rectOf(FlightPiece.text, ancestor: ancestor()),
      to: () => to.rectOf(FlightPiece.text, ancestor: destAncestor()),
      fromVisible: () =>
          from.visibleRectOf(FlightPiece.text, ancestor: ancestor()),
      toVisible: () =>
          to.visibleRectOf(FlightPiece.text, ancestor: destAncestor()),
      builder: (context, rect, t) => tapWrap(
        StripText(t: t, from: from.look, to: to.look, scaleWithTransform: true),
      ),
    ),
    KFlightLayer(
      from: () => from.rectOf(FlightPiece.play, ancestor: ancestor()),
      to: () => to.rectOf(FlightPiece.play, ancestor: destAncestor()),
      fromVisible: () =>
          from.visibleRectOf(FlightPiece.play, ancestor: ancestor()),
      toVisible: () =>
          to.visibleRectOf(FlightPiece.play, ancestor: destAncestor()),
      horizontalCurve: KPanelFeel.controlsHorizontalProgress,
      builder: (context, rect, t) =>
          StripPlay(rect: rect, t: t, from: from.look, to: to.look),
    ),
    KFlightLayer(
      from: () => from.rectOf(FlightPiece.next, ancestor: ancestor()),
      to: () => to.rectOf(FlightPiece.next, ancestor: destAncestor()),
      fromVisible: () =>
          from.visibleRectOf(FlightPiece.next, ancestor: ancestor()),
      toVisible: () =>
          to.visibleRectOf(FlightPiece.next, ancestor: destAncestor()),
      horizontalCurve: KPanelFeel.controlsHorizontalProgress,
      builder: (context, rect, t) => StripNext(
        t: t,
        from: from.look,
        to: to.look,
        scaleWithTransform: true,
      ),
    ),
  ];
}

/// The four flying layers between [source] and the queue strip. A piece whose
/// source rect cannot be read (or is wholly scrolled out of sight) fades
/// instead of flying.
List<KFlightLayer> queueFlightLayers(
  FlightSource source,
  KQueueStripGeometry strip, {
  VoidCallback? onTapPiece,
}) => [
  KFlightLayer(
    from: () => source.rectOf(FlightPiece.cover),
    to: () => strip.cover,
    reaches: () => source.look?.coverTurn != null,
    fromVisible: () => source.visibleRectOf(FlightPiece.cover),
    builder: (context, rect, t) => GestureDetector(
      onTap: onTapPiece,
      child: StripCover(rect: rect, t: t, from: source.look),
    ),
  ),
  KFlightLayer(
    from: () => source.rectOf(FlightPiece.text),
    to: () => strip.text,
    fromVisible: () => source.visibleRectOf(FlightPiece.text),
    builder: (context, rect, t) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTapPiece,
      child: StripText(t: t, from: source.look, scaleWithTransform: true),
    ),
  ),
  KFlightLayer(
    from: () => source.rectOf(FlightPiece.play),
    to: () => strip.play,
    horizontalCurve: KPanelFeel.controlsHorizontalProgress,
    fromVisible: () => source.visibleRectOf(FlightPiece.play),
    builder: (context, rect, t) =>
        StripPlay(rect: rect, t: t, from: source.look),
  ),
  KFlightLayer(
    from: () => source.rectOf(FlightPiece.next),
    to: () => strip.next,
    horizontalCurve: KPanelFeel.controlsHorizontalProgress,
    fromVisible: () => source.visibleRectOf(FlightPiece.next),
    builder: (context, rect, t) =>
        StripNext(t: t, from: source.look, scaleWithTransform: true),
  ),
];
