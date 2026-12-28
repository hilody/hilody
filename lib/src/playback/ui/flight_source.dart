import 'dart:math' as math;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The four pieces that fly between player surfaces (mini player, Now Playing,
/// queue strip).
enum FlightPiece { cover, text, play, next }

/// The records and the stage of a record cover are gone over this share of the
/// panel's way off the page.
const double recordFadeShare = 0.3;

/// How a surface draws its title, artist, cover corners and buttons, so a
/// flight can move between any two looks. Styles are already resolved from the
/// theme. A null style means "the Now Playing text".
class FlightLook {
  const FlightLook({
    this.title,
    this.artist,
    required this.coverRadius,
    this.coverFade = 0,
    this.coverFadeAxis = Axis.vertical,
    this.coverShade,
    this.coverShadeHeight = 0,
    this.coverArc,
    this.coverDecodeSize,
    this.coverTurn,
    this.coverPaused,
    this.coverOnRecord = false,
    this.prominentNext = true,
    this.playInset = 0,
    this.plainPlay = false,
    this.maxTextScale,
    this.playIconSize,
    this.nextIconSize,
  });

  final TextStyle? title;
  final TextStyle? artist;
  final BorderRadius coverRadius;

  /// Share of the cover that fades out at its lower edge, or with a
  /// horizontal [coverFadeAxis] at its right edge.
  final double coverFade;
  final Axis coverFadeAxis;

  /// The shade behind the status bar over the top of the cover, and how far
  /// down it reaches; null draws none.
  final Color? coverShade;
  final double coverShadeHeight;

  /// The round lower edge the cover is cut to on this surface.
  final ArcGeometry? coverArc;

  /// The size the surface's picture is decoded at, so that the flight does
  /// not decode it again; null for the cover box's.
  final double? coverDecodeSize;

  /// How far the picture is turned on this surface now, in radians (the label
  /// of the turntable, the floating pill's cover); a flight turns it the short
  /// way to the other surface's angle, or upright.
  final double Function()? coverTurn;

  /// Set by the turntable only, whose turned picture is its label: whether
  /// that label is drawn paler now.
  final bool Function()? coverPaused;

  /// The surface draws a record or a stage around the cover, going over
  /// [recordFadeShare]: what would be drawn across it waits.
  final bool coverOnRecord;

  /// Whether the surface draws its Next button in full strength (`onSurface`,
  /// Now Playing) rather than the quiet colour (mini player / strip).
  final bool prominentNext;

  /// Space on each side between the Play hit target and its filled disc.
  final double playInset;

  /// The surface draws Play without a disc (the floating pill): the disc comes
  /// in with the flight.
  final bool plainPlay;

  /// Cap on the text scale factor at this surface (the mini player caps it to
  /// fit its fixed card height; Now Playing does not).
  final double? maxTextScale;

  /// Play icon size on this surface (defaults to Now Playing / strip size).
  final double? playIconSize;

  /// Next icon size on this surface (defaults to Now Playing / strip size).
  final double? nextIconSize;
}

/// The angle of the [KRecordTurner] above [key]; 0 while there is none.
double coverTurnAt(GlobalKey key) {
  try {
    final turn = key.currentContext
        ?.getInheritedWidgetOfExactType<KRecordTurn>();
    return turn?.angle.value ?? 0;
  } on Object {
    // The surface is leaving the tree in this frame.
    return 0;
  }
}

/// The share of its turn a cover has made at [t] of its way when the pill is
/// at 0 ([pillFirst]) or at 1: all of it within 0.4 of the way from the pill,
/// while the cover is small and round. The panel would cut the corners of a
/// large tilted one, also under a finger that holds it half open.
double pillTurnShare(double t, {required bool pillFirst}) {
  final left = 1 - ((pillFirst ? t : 1 - t) / 0.4).clamp(0.0, 1.0);
  final share = 1 - left * left;
  return pillFirst ? share : 1 - share;
}

/// The angle of a cover flying from [from] to [to], the short way, with the
/// share [t] of the turn made. A missing end is upright.
double coverTurnBetween(
  double Function()? from,
  double Function()? to,
  double t,
) {
  double short(double angle) => (angle + math.pi) % (2 * math.pi) - math.pi;
  final start = short(from?.call() ?? 0);
  return start + short((to?.call() ?? 0.0) - start) * t.clamp(0.0, 1.0);
}

/// A surface a flight starts from or lands on: it owns a key per piece (to
/// read where the piece is) and a counted flag the surface uses to hide its
/// own pieces while one or more flights draw them, so nothing shows twice.
class FlightSource {
  FlightSource({
    this.flies = const {
      FlightPiece.cover,
      FlightPiece.text,
      FlightPiece.play,
      FlightPiece.next,
    },
  }) : keys = {for (final p in FlightPiece.values) p: GlobalKey()};

  /// The pieces the flights of this surface draw; the others stay on it while
  /// it is [hidden].
  final Set<FlightPiece> flies;

  final Map<FlightPiece, GlobalKey> keys;

  /// Look of the surface's pieces; the surface sets it when it builds. Null
  /// means the Now Playing look.
  FlightLook? look;

  /// True while at least one flight is hiding the pieces it [flies].
  final ValueNotifier<bool> hidden = ValueNotifier(false);
  int _hideCount = 0;
  bool _disposed = false;

  /// Increments the hide count; ignored once the surface is disposed.
  void hide() {
    if (_disposed) return;
    _hideCount++;
    hidden.value = true;
  }

  /// Decrements the hide count (clamped at 0); ignored once disposed.
  void show() {
    if (_disposed) return;
    if (_hideCount > 0) _hideCount--;
    hidden.value = _hideCount > 0;
  }

  GlobalKey key(FlightPiece piece) => keys[piece]!;

  /// The piece's rect relative to [ancestor] (null = global), or null when it
  /// is not on screen (not mounted, not laid out).
  Rect? rectOf(FlightPiece piece, {RenderObject? ancestor}) {
    final context = keys[piece]?.currentContext;
    if (context == null) return null;
    try {
      final object = context.findRenderObject();
      if (object is! RenderBox || !object.attached || !object.hasSize) {
        return null;
      }
      return object.localToGlobal(Offset.zero, ancestor: ancestor) &
          object.size;
    } on Object {
      return null;
    }
  }

  /// [rectOf] clipped by the viewport of the nearest [Scrollable] above the
  /// piece. Returns [Rect.zero] when the piece is wholly scrolled out of sight,
  /// or null when [rectOf] is null.
  Rect? visibleRectOf(FlightPiece piece, {RenderObject? ancestor}) {
    final rect = rectOf(piece, ancestor: ancestor);
    if (rect == null) return null;
    final context = keys[piece]?.currentContext;
    if (context == null) return rect;
    try {
      final scrollable = Scrollable.maybeOf(context);
      final vpObject = scrollable?.context.findRenderObject();
      if (vpObject is! RenderBox || !vpObject.attached || !vpObject.hasSize) {
        return rect;
      }
      final viewport =
          vpObject.localToGlobal(Offset.zero, ancestor: ancestor) &
          vpObject.size;
      final clipped = rect.intersect(viewport);
      return clipped.isEmpty ? Rect.zero : clipped;
    } on Object {
      return rect;
    }
  }

  void dispose() {
    _disposed = true;
    hidden.dispose();
  }
}

/// Wraps one piece of a [FlightSource]: keeps its key and, when the piece is
/// one that flies, hides it (still laid out, so its rect stays readable) while
/// the source is flying.
class FlightPieceHost extends StatelessWidget {
  const FlightPieceHost({
    super.key,
    required this.source,
    required this.piece,
    required this.child,
  });

  final FlightSource source;
  final FlightPiece piece;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: source.hidden,
      builder: (context, hidden, child) => Opacity(
        opacity: hidden && source.flies.contains(piece) ? 0 : 1,
        child: KeyedSubtree(key: source.key(piece), child: child!),
      ),
      child: child,
    );
  }
}
