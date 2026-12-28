import 'dart:math' as math;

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
  Rect? toRect(FlightPiece piece) => to.rectOf(piece, ancestor: destAncestor());
  Rect? startNext() => _lacksNext(from)
      ? _besidePlay(
          start(FlightPiece.play),
          toRect(FlightPiece.play),
          toRect(FlightPiece.next),
        )
      : start(FlightPiece.next);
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
      from: startNext,
      to: () => to.rectOf(FlightPiece.next, ancestor: destAncestor()),
      fromVisible: () =>
          _lacksNext(from) ? null : startVisible(FlightPiece.next),
      toVisible: () =>
          to.visibleRectOf(FlightPiece.next, ancestor: destAncestor()),
      horizontalCurve: KPanelFeel.controlsHorizontalProgress,
      builder: (context, rect, t) => StripNext(
        t: t,
        from: from.look,
        to: to.look,
        scaleWithTransform: true,
        appearing: _lacksNext(from),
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
    KFlightLayer(
      from: () => source.rectOf(FlightPiece.play),
      to: () => strip.play,
      horizontalCurve: KPanelFeel.controlsHorizontalProgress,
      fromVisible: () => source.visibleRectOf(FlightPiece.play),
      builder: (context, rect, t) =>
          StripPlay(rect: rect, t: t, from: source.look),
    ),
    KFlightLayer(
      from: () => _lacksNext(source)
          ? _besidePlay(source.rectOf(FlightPiece.play), strip.play, strip.next)
          : source.rectOf(FlightPiece.next),
      to: () => strip.next,
      horizontalCurve: KPanelFeel.controlsHorizontalProgress,
      fromVisible: () =>
          _lacksNext(source) ? null : source.visibleRectOf(FlightPiece.next),
      builder: (context, rect, t) => StripNext(
        t: t,
        from: source.look,
        scaleWithTransform: true,
        appearing: _lacksNext(source),
      ),
    ),
  ];
}

/// The pill may lack Next: Next then comes in beside Play instead of fading
/// where it lands, which the flying Play crosses.
bool _lacksNext(FlightSource source) =>
    (source.look?.plainPlay ?? false) &&
    source.rectOf(FlightPiece.next) == null;

/// Play's slot moved over towards the side Next lands on.
Rect? _besidePlay(Rect? play, Rect? toPlay, Rect? toNext) {
  if (play == null || toPlay == null || toNext == null) return null;
  // Next goes sideways as t², both sizes grow as t. With s = half of what the
  // two grow by and s / 2 between them at the start, the room between them is
  // s / 2 · (1 - t)² + (room at the end) · t²: never below 0.
  final gap = math.max(0.0, toPlay.width + toNext.width - 2 * play.width) / 4;
  final side = toNext.center.dx < toPlay.center.dx ? -1 : 1;
  return play.shift(Offset(side * (play.width + gap), 0));
}
