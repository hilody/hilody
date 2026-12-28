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
  Offset Function()? fromOrigin,
}) {
  // A [from] outside [ancestor] is read on the screen and moved to where
  // [ancestor] starts.
  Rect? start(FlightPiece piece) => fromOrigin == null
      ? from.rectOf(piece, ancestor: ancestor())
      : from.rectOf(piece)?.shift(-fromOrigin());
  Rect? startVisible(FlightPiece piece) => fromOrigin == null
      ? from.visibleRectOf(piece, ancestor: ancestor())
      : start(piece);
  final destAncestor = toAncestor ?? ancestor;
  Widget tapWrap(Widget child) => onTapPiece == null
      ? child
      : GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTapPiece,
          child: child,
        );
  final play = KFlightLayer(
    from: () => start(FlightPiece.play),
    to: () => to.rectOf(FlightPiece.play, ancestor: destAncestor()),
    fromVisible: () => startVisible(FlightPiece.play),
    toVisible: () =>
        to.visibleRectOf(FlightPiece.play, ancestor: destAncestor()),
    horizontalCurve: KPanelFeel.controlsHorizontalProgress,
    builder: (context, rect, t) =>
        StripPlay(rect: rect, t: t, from: from.look, to: to.look),
  );
  return [
    KFlightLayer(
      from: () => start(FlightPiece.cover),
      to: () => to.rectOf(FlightPiece.cover, ancestor: destAncestor()),
      reaches: () => from.look?.coverTurn != null || to.look?.coverTurn != null,
      fromVisible: () => startVisible(FlightPiece.cover),
      toVisible: () =>
          to.visibleRectOf(FlightPiece.cover, ancestor: destAncestor()),
      builder: (context, rect, t) =>
          tapWrap(StripCover(rect: rect, t: t, from: from.look, to: to.look)),
    ),
    KFlightLayer(
      from: () => start(FlightPiece.text),
      to: () => to.rectOf(FlightPiece.text, ancestor: destAncestor()),
      fromVisible: () => startVisible(FlightPiece.text),
      toVisible: () =>
          to.visibleRectOf(FlightPiece.text, ancestor: destAncestor()),
      builder: (context, rect, t) => tapWrap(
        StripText(t: t, from: from.look, to: to.look, scaleWithTransform: true),
      ),
    ),
    play,
    KFlightLayer(
      from: () => start(FlightPiece.next),
      to: () => to.rectOf(FlightPiece.next, ancestor: destAncestor()),
      fromVisible: () => startVisible(FlightPiece.next),
      toVisible: () =>
          to.visibleRectOf(FlightPiece.next, ancestor: destAncestor()),
      horizontalCurve: KPanelFeel.controlsHorizontalProgress,
      waits: _nextWaits(
        from,
        play,
        () => to.rectOf(FlightPiece.next, ancestor: destAncestor()),
      ),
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
}) {
  final play = KFlightLayer(
    from: () => source.rectOf(FlightPiece.play),
    to: () => strip.play,
    horizontalCurve: KPanelFeel.controlsHorizontalProgress,
    fromVisible: () => source.visibleRectOf(FlightPiece.play),
    builder: (context, rect, t) =>
        StripPlay(rect: rect, t: t, from: source.look),
  );
  return [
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
    play,
    KFlightLayer(
      from: () => source.rectOf(FlightPiece.next),
      to: () => strip.next,
      horizontalCurve: KPanelFeel.controlsHorizontalProgress,
      fromVisible: () => source.visibleRectOf(FlightPiece.next),
      waits: _nextWaits(source, play, () => strip.next),
      builder: (context, rect, t) =>
          StripNext(t: t, from: source.look, scaleWithTransform: true),
    ),
  ];
}

/// The pill may lack Next: it then fades in where it lands, but only once the
/// flying Play is out of that place. Flights from the card keep their fade.
bool Function(double t) _nextWaits(
  FlightSource source,
  KFlightLayer play,
  Rect? Function() next,
) => (t) {
  if (!(source.look?.plainPlay ?? false)) return false;
  final disc = KSharedFlight.rectAt(play, t);
  final place = next();
  return disc != null && place != null && disc.overlaps(place);
};
