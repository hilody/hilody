part of 'k_play_button.dart';

/// Where the loading shape is in its animation.
enum _Phase { idle, loading, settling }

/// Shapes the disc passes through while a track loads, after the circle.
/// Closest [MaterialShapes] to the approved set: pentagon, 9-sided cookie,
/// 4- and 8-leaf clovers, 12-sided cookie, 6-sided cookie (soft hexagon).
final List<RoundedPolygon> _loadingShapes = [
  MaterialShapes.cookie9Sided,
  MaterialShapes.pentagon,
  MaterialShapes.clover4Leaf,
  MaterialShapes.clover8Leaf,
  MaterialShapes.cookie12Sided,
  MaterialShapes.cookie6Sided,
];

/// Index meaning "the circle" in [_morph] and [_fitOf].
const int _circle = -1;

/// Border of shape [i] (or the circle); morphing between two of them is
/// `ShapeBorder.lerp`, which `MaterialShapeBorder` turns into a shape morph.
OutlinedBorder _border(int i) => MaterialShapeBorder(
  shape: i == _circle ? MaterialShapes.circle : _loadingShapes[i],
);

const Rect _unit = Rect.fromLTWH(0, 0, 1, 1);

final Map<int, double> _fits = {};

/// Scale (about the centre of the unit square) that keeps shape [i] inside
/// the circle of the disc at any turn angle: shapes are normalised to the
/// square, so their corners would leave the disc when rotated.
double _fitOf(int i) => _fits.putIfAbsent(i, () {
  if (i == _circle) return 1;
  var radius = 0.0;
  for (final metric in _border(i).getOuterPath(_unit).computeMetrics()) {
    for (var d = 0.0; d <= metric.length; d += metric.length / 720) {
      final p = metric.getTangentForOffset(d)!.position;
      radius = math.max(radius, (p - const Offset(0.5, 0.5)).distance);
    }
  }
  return math.min(1, 0.5 / radius);
});

/// Time position in shape steps; the first step is circle to shape 0.
({int from, int to, double t}) _step(Duration elapsed) {
  final q = elapsed.inMicroseconds / KMotion.loadingShape.inMicroseconds;
  if (q < 1) return (from: _circle, to: 0, t: q);
  final n = _loadingShapes.length;
  final i = (q - 1).floor();
  return (from: i % n, to: (i + 1) % n, t: (q - 1) - i);
}

/// The shape to settle from: the nearer end of the step that is running.
int _nearestShape(Duration elapsed) {
  final s = _step(elapsed);
  return s.t < 0.5 ? s.from : s.to;
}

/// State of the animation the painter reads; notifies it once per frame.
class _ShapeClock extends ChangeNotifier {
  Duration elapsed = Duration.zero;

  /// Reduced motion: shape 0 stands still.
  bool still = false;

  /// Shape the settle starts from; [_circle] when not settling.
  int settleFrom = _circle;
  Duration settleStart = Duration.zero;

  void reset({required bool still}) {
    this.still = still;
    elapsed = Duration.zero;
    settleFrom = _circle;
    notifyListeners();
  }

  void tick(Duration value) {
    elapsed = value;
    notifyListeners();
  }
}

/// The outline at this moment in the unit square (centre 0.5, 0.5), turn not
/// applied, already scaled to stay inside the disc.
Path _outline(_ShapeClock c) {
  if (c.still) return _scaled(_border(0).getOuterPath(_unit), _fitOf(0));
  final int from;
  final int to;
  final double t;
  if (c.settleFrom != _circle) {
    from = c.settleFrom;
    to = _circle;
    final raw = (c.elapsed - c.settleStart).inMicroseconds;
    t = (raw / KMotion.loadingSettle.inMicroseconds).clamp(0.0, 1.0);
  } else {
    final s = _step(c.elapsed);
    from = s.from;
    to = s.to;
    t = s.t;
  }
  final eased = KMotion.emphasized.transform(t);
  final border = ShapeBorder.lerp(_border(from), _border(to), eased)!;
  return _scaled(
    border.getOuterPath(_unit),
    _lerp(_fitOf(from), _fitOf(to), eased),
  );
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

Path _scaled(Path path, double fit) => path.transform(
  (Matrix4.identity()
        ..translateByDouble(0.5, 0.5, 0, 1)
        ..scaleByDouble(fit, fit, 1, 1)
        ..translateByDouble(-0.5, -0.5, 0, 1))
      .storage,
);

/// The loading outline [elapsed] after loading began (unit square, centre
/// 0.5, 0.5, no turn); [still] gives the reduced-motion shape.
@visibleForTesting
Path playLoadingOutline(Duration elapsed, {bool still = false}) => _outline(
  _ShapeClock()
    ..elapsed = elapsed
    ..still = still,
);

/// Draws the loading shape. It gets only a colour and the clock, so a later
/// skin replaces this class and nothing else.
class _PlayLoadingShapePainter extends CustomPainter {
  _PlayLoadingShapePainter({required this.clock, required this.color})
    : super(repaint: clock);

  final _ShapeClock clock;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final turn = clock.still
        ? 0.0
        : clock.elapsed.inMicroseconds /
              KMotion.loadingTurn.inMicroseconds *
              2 *
              math.pi;
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..rotate(turn)
      ..scale(size.width, size.height)
      ..translate(-0.5, -0.5)
      ..drawPath(_outline(clock), Paint()..color = color)
      ..restore();
  }

  @override
  bool shouldRepaint(_PlayLoadingShapePainter old) =>
      old.color != color || old.clock != clock;
}
