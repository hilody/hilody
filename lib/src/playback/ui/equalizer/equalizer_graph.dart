import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/equalizer.dart';
import 'equalizer_curve.dart';
import 'equalizer_labels.dart';
import 'equalizer_spectrum_bars.dart';

/// The ten bands as vertical sliders over the response curve, the zone names
/// above and the frequencies below.
///
/// A press only selects a band; the level then follows the finger from where
/// it stood. A finger (not a mouse) gets a magnifier on the other half.
class EqualizerGraph extends StatefulWidget {
  const EqualizerGraph({
    super.key,
    required this.gains,
    required this.selected,
    required this.onSelected,
    required this.onChanged,
    required this.onCommitted,
    required this.onCanceled,
    required this.desktop,
    this.ghost = false,
    this.off = false,
  });

  final List<double> gains;
  final int selected;
  final ValueChanged<int> onSelected;

  /// A level on the way; saved by [onCommitted].
  final void Function(int band, double db) onChanged;
  final VoidCallback onCommitted;
  final VoidCallback onCanceled;
  final bool desktop;

  /// Curve and dots dimmed (hearing the original).
  final bool ghost;

  /// The equalizer is off: no colour.
  final bool off;

  @override
  State<EqualizerGraph> createState() => _EqualizerGraphState();
}

class _EqualizerGraphState extends State<EqualizerGraph> {
  static const double _wheelScroll = 40;

  /// A finger drags a band from this far above or below its dot; elsewhere on
  /// the graph a swipe scrolls the page.
  static const double _dotReach = 28;

  final List<FocusNode> _nodes = [
    for (var i = 0; i < equalizerFrequencies.length; i++)
      FocusNode(debugLabel: 'Equalizer band $i'),
  ];

  /// The drag under way: its band, where it counts from and the level then.
  int? _band;
  double _fromY = 0;
  double _fromDb = 0;
  bool _dragged = false;

  int? _zoom;
  int? _hover;
  int? _focused;

  /// The focus came from a press, which shows no ring until a key is used.
  bool _byPointer = false;
  double _scroll = 0;

  /// Last level reported, until the parent brings it back.
  final Map<int, double> _sent = {};

  double get _height => widget.desktop ? 232 : 224;

  double _level(int band) => _sent[band] ?? widget.gains[band];

  @override
  void didUpdateWidget(EqualizerGraph old) {
    super.didUpdateWidget(old);
    _sent.clear();
  }

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  /// [db] on the drag step.
  double _snap(double db) => (db / equalizerStepDb).round() * equalizerStepDb;

  bool _send(int band, double db) {
    final old = _level(band);
    final next = db.clamp(-equalizerMaxDb, equalizerMaxDb).toDouble();
    if (next == old) return false;
    // One tick on the phone when the level reaches or crosses 0.
    if (!widget.desktop && old != 0 && old.sign != next.sign) {
      HapticFeedback.selectionClick();
    }
    _sent[band] = next;
    widget.onChanged(band, next);
    return true;
  }

  void _stepTo(int band, double db) {
    widget.onSelected(band);
    if (_send(band, _snap(db))) widget.onCommitted();
  }

  void _start(int band, PointerDeviceKind kind) {
    _nodes[band].requestFocus();
    widget.onSelected(band);
    setState(() {
      _band = band;
      _fromDb = widget.gains[band];
      _dragged = false;
      _byPointer = true;
      _zoom =
          kind == PointerDeviceKind.mouse || kind == PointerDeviceKind.trackpad
          ? null
          : band;
    });
  }

  /// A finger tapped the column of [band] away from its dot.
  void _select(int band) {
    if (KDragGroupScope.maybeOf(context)?.busy ?? false) return;
    _nodes[band].requestFocus();
    widget.onSelected(band);
    setState(() => _byPointer = true);
  }

  void _move(Offset at) {
    final band = _band;
    if (band == null) return;
    final travel = _fromY - at.dy;
    final perPixel = equalizerMaxDb / (_height / 2 - equalizerPlotInset);
    final delta = travel * perPixel;
    // Within half a step nothing moves, so an off-step level stays as it is.
    final db = (delta / equalizerStepDb).round() == 0
        ? _fromDb
        : _snap(_fromDb + delta);
    if (_send(band, db)) _dragged = true;
  }

  void _end({required bool canceled}) {
    if (_band == null) return;
    final dragged = _dragged;
    setState(() {
      _band = null;
      _zoom = null;
    });
    _sent.clear();
    if (dragged) (canceled ? widget.onCanceled : widget.onCommitted)();
  }

  KeyEventResult _onKey(int band, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    // Any key, Tab and the side arrows too, brings the ring back.
    if (_byPointer) setState(() => _byPointer = false);
    final key = event.logicalKey;
    final delta = switch (key) {
      LogicalKeyboardKey.arrowUp => equalizerStepDb,
      LogicalKeyboardKey.arrowDown => -equalizerStepDb,
      LogicalKeyboardKey.pageUp => 3.0,
      LogicalKeyboardKey.pageDown => -3.0,
      _ => null,
    };
    if (delta != null) {
      _stepTo(band, _level(band) + delta);
    } else if (key == LogicalKeyboardKey.digit0 ||
        key == LogicalKeyboardKey.numpad0) {
      _stepTo(band, 0);
    } else if (key == LogicalKeyboardKey.arrowLeft && band > 0) {
      _nodes[band - 1].requestFocus();
    } else if (key == LogicalKeyboardKey.arrowRight && band < 9) {
      _nodes[band + 1].requestFocus();
    } else if (key != LogicalKeyboardKey.arrowLeft &&
        key != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _onSignal(int band, PointerSignalEvent event) {
    // Only the focused band: otherwise the page scrolls.
    if (event is! PointerScrollEvent || !_nodes[band].hasPrimaryFocus) return;
    // Claimed, so the page under the graph does not scroll.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _scroll += event.scrollDelta.dy;
      final notches = (_scroll / _wheelScroll).truncate();
      if (notches == 0) return;
      _scroll -= notches * _wheelScroll;
      _stepTo(band, _level(band) - notches.sign * equalizerStepDb);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.labelSmall!;
    // Ten labels share one width: they stop growing at 130 %.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(child: _zones(l10n, theme)),
            Semantics(
              container: true,
              explicitChildNodes: true,
              label: l10n.playbackEqBands,
              // Leaving the whole graph forgets the press, so the ring is
              // back when the focus returns.
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                includeSemantics: false,
                onFocusChange: (focused) {
                  if (!focused) setState(() => _byPointer = false);
                },
                child: SizedBox(
                  height: _height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // The hover and focus marks lie under the picture.
                      Positioned.fill(child: _marks(scheme)),
                      Positioned.fill(
                        child: EqualizerSpectrumBars(
                          gains: widget.gains,
                          // Hearing the original: the curve adds nothing.
                          raw: widget.ghost || widget.off,
                          off: widget.off,
                        ),
                      ),
                      Positioned.fill(
                        child: ExcludeSemantics(
                          // Its own layer: the moving bars do not repaint it.
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: EqualizerGraphPainter(
                                gains: widget.gains,
                                selected: widget.selected,
                                zoom: _zoom,
                                ghost: widget.ghost,
                                off: widget.off,
                                scheme: scheme,
                                ground: scheme.surfaceContainerLow,
                                scale: small.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                                zoomLabel: _zoom == null
                                    ? null
                                    : '${equalizerShortNames[_zoom!]} · '
                                          '${equalizerDbText(context, widget.gains[_zoom!])}',
                                textScaler: MediaQuery.textScalerOf(context),
                                direction: Directionality.of(context),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned.fill(child: _sliders(context)),
                    ],
                  ),
                ),
              ),
            ),
            ExcludeSemantics(child: _frequencies(theme)),
          ],
        ),
      ),
    );
  }

  Widget _zones(AppLocalizations l10n, ThemeData theme) => Padding(
    padding: const EdgeInsets.only(top: KSpace.x2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var zone = 0; zone < equalizerZones.length; zone++)
          Expanded(
            flex: equalizerZones[zone].$2 - equalizerZones[zone].$1 + 1,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: KSpace.x1),
              padding: const EdgeInsets.only(bottom: KSpace.x1),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: equalizerZoneColor(theme.colorScheme, zone),
                    width: 2,
                  ),
                ),
              ),
              child: Text(
                equalizerZoneName(l10n, zone),
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: equalizerZoneColor(theme.colorScheme, zone),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _frequencies(ThemeData theme) => Row(
    children: [
      for (var i = 0; i < equalizerShortNames.length; i++)
        Expanded(
          child: Text(
            equalizerShortNames[i],
            textAlign: TextAlign.center,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: theme.textTheme.labelSmall?.copyWith(
              color: i == widget.selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
              fontWeight: i == widget.selected ? FontWeight.w700 : null,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
    ],
  );

  Widget _marks(ColorScheme scheme) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < equalizerFrequencies.length; i++)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(1),
            child: KFocusRing(
              focused: _focused == i && !_byPointer,
              radius: KRadius.xs,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _hover == i
                      ? scheme.onSurface.withValues(alpha: 0.08)
                      : null,
                  borderRadius: KRadius.xs,
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _sliders(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < equalizerFrequencies.length; i++)
        Expanded(child: _slider(context, i)),
    ],
  );

  Widget _slider(BuildContext context, int i) {
    final db = widget.gains[i];
    String text(double v) => equalizerDbText(
      context,
      v.clamp(-equalizerMaxDb, equalizerMaxDb).toDouble(),
    );
    return Semantics(
      container: true,
      slider: true,
      focusable: true,
      selected: i == widget.selected,
      label: equalizerNames[i],
      value: text(db),
      increasedValue: text(_snap(db + equalizerStepDb)),
      decreasedValue: text(_snap(db - equalizerStepDb)),
      onIncrease: () => _stepTo(i, _level(i) + equalizerStepDb),
      onDecrease: () => _stepTo(i, _level(i) - equalizerStepDb),
      child: Focus(
        focusNode: _nodes[i],
        onKeyEvent: (_, event) => _onKey(i, event),
        onFocusChange: (focused) {
          if (focused) widget.onSelected(i);
          setState(() {
            if (focused) {
              _focused = i;
            } else if (_focused == i) {
              _focused = null;
            }
          });
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeUpDown,
          onEnter: (_) => setState(() => _hover = i),
          onExit: (_) => setState(() => _hover = null),
          child: Listener(
            onPointerSignal: (e) => _onSignal(i, e),
            child: GestureDetector(
              excludeFromSemantics: true,
              onTap: () => _select(i),
              child: KDragArea(
                touchFrom: (at) =>
                    (at.dy - equalizerDbToY(widget.gains[i], _height)).abs() <=
                    _dotReach,
                onStart: (_, kind) => _start(i, kind),
                onDragStart: (at) => _fromY = at.dy,
                onUpdate: _move,
                onEnd: () => _end(canceled: false),
                onCancel: () => _end(canceled: true),
                onDoubleTap: () => _stepTo(i, 0),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Grid, curve, dots, dB scale and the magnifier.
class EqualizerGraphPainter extends CustomPainter {
  EqualizerGraphPainter({
    required this.gains,
    required this.selected,
    required this.zoom,
    required this.ghost,
    required this.off,
    required this.scheme,
    required this.ground,
    required this.scale,
    required this.zoomLabel,
    required this.textScaler,
    required this.direction,
  });

  static const double _zoomRadius = 54;
  static const double _zoomFactor = 2.1;

  final List<double> gains;
  final int selected;

  /// The band under a finger, shown enlarged; null without one.
  final int? zoom;
  final bool ghost;
  final bool off;
  final ColorScheme scheme;
  final Color ground;
  final TextStyle scale;
  final String? zoomLabel;
  final TextScaler textScaler;
  final TextDirection direction;

  Color _zone(int zone) =>
      off ? scheme.onSurfaceVariant : equalizerZoneColor(scheme, zone);

  Offset _dot(int i, Size size) => Offset(
    equalizerBandX(i, size.width),
    equalizerDbToY(gains[i], size.height),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final points = equalizerCurve(gains, size);
    _zeroLine(canvas, size);
    final grid = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = 1;
    for (var i = 0; i < gains.length; i++) {
      final x = equalizerBandX(i, size.width);
      _dashed(
        canvas,
        Offset(x, equalizerPlotInset),
        Offset(x, size.height - equalizerPlotInset),
        2,
        5,
        grid,
      );
    }
    if (ghost) {
      canvas.saveLayer(
        null,
        Paint()..color = scheme.surface.withValues(alpha: 0.28),
      );
    }
    _curve(canvas, size, points);
    for (var i = 0; i < gains.length; i++) {
      final at = _dot(i, size);
      final r = i == selected ? 9.0 : 7.0;
      canvas.drawCircle(at, r, Paint()..color = _zone(equalizerZoneOf(i)));
      canvas.drawCircle(
        at,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = i == selected ? scheme.onSurface : ground,
      );
    }
    if (ghost) canvas.restore();
    _text(canvas, '+${equalizerMaxDb.toInt()} dB', scale, Offset.zero);
    _text(
      canvas,
      '−${equalizerMaxDb.toInt()} dB',
      scale,
      Offset(0, size.height),
      bottom: true,
    );
    final i = zoom;
    if (i != null) _magnify(canvas, size, points, i);
  }

  void _zeroLine(Canvas canvas, Size size) => _dashed(
    canvas,
    Offset(0, size.height / 2),
    Offset(size.width, size.height / 2),
    6,
    5,
    Paint()
      ..color = scheme.outline
      ..strokeWidth = 1,
  );

  void _curve(Canvas canvas, Size size, List<Offset> points) {
    final colors = [for (var z = 0; z < 3; z++) _zone(z)];
    Shader shade(double alpha) => LinearGradient(
      colors: [for (final c in colors) c.withValues(alpha: alpha)],
      stops: const [0.25, 0.55, 0.85],
    ).createShader(Offset.zero & size);
    final line = equalizerPath(points);
    final area = Path.from(line)
      ..lineTo(size.width, size.height / 2)
      ..lineTo(0, size.height / 2)
      ..close();
    canvas.drawPath(area, Paint()..shader = shade(0.14));
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..shader = shade(1),
    );
  }

  /// A round magnifier on the other half of the graph, so the finger never
  /// covers the value.
  void _magnify(Canvas canvas, Size size, List<Offset> points, int i) {
    const r = _zoomRadius;
    final dot = _dot(i, size);
    final centre = Offset(
      i < 5 ? size.width - r - KSpace.x2 : r + KSpace.x2,
      dot.dy.clamp(r + 2, size.height - r - 12).toDouble(),
    );
    final circle = Rect.fromCircle(center: centre, radius: r);
    canvas.drawOval(circle, Paint()..color = scheme.surfaceContainerHighest);
    canvas
      ..save()
      ..clipPath(Path()..addOval(circle))
      ..translate(
        centre.dx - _zoomFactor * dot.dx,
        centre.dy - _zoomFactor * dot.dy,
      )
      ..scale(_zoomFactor);
    _zeroLine(canvas, size);
    _curve(canvas, size, points);
    canvas.drawCircle(dot, 7, Paint()..color = _zone(equalizerZoneOf(i)));
    canvas.restore();
    canvas.drawOval(
      circle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = scheme.primary,
    );
    final label = _painter(
      zoomLabel!,
      scale.copyWith(color: scheme.surface, fontWeight: FontWeight.w700),
    );
    final at = Offset(centre.dx, centre.dy + r - 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: at,
          width: label.width + KSpace.x4,
          height: label.height + KSpace.x1,
        ),
        const Radius.circular(999),
      ),
      Paint()..color = scheme.onSurface,
    );
    label.paint(canvas, at - label.size.center(Offset.zero));
    label.dispose();
  }

  TextPainter _painter(String text, TextStyle style) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: direction,
    textScaler: textScaler,
  )..layout();

  void _text(
    Canvas canvas,
    String text,
    TextStyle style,
    Offset at, {
    bool bottom = false,
  }) {
    final painter = _painter(text, style);
    painter.paint(canvas, bottom ? at - Offset(0, painter.height) : at);
    painter.dispose();
  }

  void _dashed(
    Canvas canvas,
    Offset from,
    Offset to,
    double on,
    double gap,
    Paint paint,
  ) {
    final length = (to - from).distance;
    final step = (to - from) / length;
    for (var d = 0.0; d < length; d += on + gap) {
      canvas.drawLine(
        from + step * d,
        from + step * (d + on).clamp(0, length).toDouble(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(EqualizerGraphPainter old) =>
      old.gains != gains ||
      old.selected != selected ||
      old.zoom != zoom ||
      old.ghost != ghost ||
      old.off != off ||
      old.scheme != scheme ||
      old.scale != scale ||
      old.textScaler != textScaler;
}
