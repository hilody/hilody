import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/equalizer.dart';
import '../../domain/spectrum.dart';
import '../../state/playback_position_provider.dart';
import '../../state/playback_providers.dart';
import '../../state/spectrum_providers.dart';
import 'equalizer_curve.dart';
import 'equalizer_labels.dart';

/// Bars that move with the music, behind the equalizer curve. Decoration: with
/// reduced motion, nothing loaded or no spectrum there is nothing at all.
class EqualizerSpectrumBars extends ConsumerWidget {
  const EqualizerSpectrumBars({
    super.key,
    required this.gains,
    required this.raw,
    required this.off,
  });

  final List<double> gains;

  /// What is heard is the track as recorded: the curve is not added.
  final bool raw;

  /// The equalizer is off: no colour.
  final bool off;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Before the spectrum is watched, so that none is computed for nothing.
    if (MediaQuery.disableAnimationsOf(context) ||
        !ref.watch(hasCurrentTrackProvider)) {
      return const SizedBox.shrink();
    }
    final spectrum = ref.watch(spectrumProvider);
    if (spectrum == null) return const SizedBox.shrink();
    return _MovingBars(spectrum: spectrum, gains: gains, raw: raw, off: off);
  }
}

class _MovingBars extends ConsumerStatefulWidget {
  const _MovingBars({
    required this.spectrum,
    required this.gains,
    required this.raw,
    required this.off,
  });

  final Spectrum spectrum;
  final List<double> gains;
  final bool raw;
  final bool off;

  @override
  ConsumerState<_MovingBars> createState() => _MovingBarsState();
}

class _MovingBarsState extends ConsumerState<_MovingBars>
    with SingleTickerProviderStateMixin {
  /// A bar while playing is never flatter than about 2 px.
  static const double _minHeight = 0.012;

  /// Under this a falling bar is gone.
  static const double _goneHeight = 0.004;

  /// How far the clock runs on without a new position (a stalled file).
  static const double _longestAhead = 1;

  /// Longest step of one frame: an unmuted ticker brings the whole muted span.
  static const double _longestFrame = 0.1;

  late final Ticker _ticker = createTicker(_onTick);
  final _frame = ValueNotifier<int>(0);
  final _heights = Float32List(spectrumBandCount);
  final _levels = Float32List(spectrumBandCount);

  /// What the curve adds at each band, dB.
  final _response = Float32List(spectrumBandCount);

  Duration _last = Duration.zero;
  Duration _reported = Duration.zero;

  /// Seconds of the track passed since [_reported].
  double _ahead = 0;
  double _speed = 1;
  bool _intent = false;
  bool _open = false;

  bool get _playing => _intent && _open;

  @override
  void initState() {
    super.initState();
    _solve();
    ref.listenManual(isPlayingProvider, (_, playing) {
      _intent = playing;
      _run();
    }, fireImmediately: true);
    ref.listenManual(
      transportViewProvider.select((t) => t.value?.speed ?? 1),
      (_, speed) => _speed = speed,
      fireImmediately: true,
    );
    ref.listenManual(playbackPositionProvider, (_, next) {
      final at = next.value;
      if (at == null) return;
      // The same position published again keeps the clock running on.
      if (at.position != _reported) {
        _reported = at.position;
        _ahead = 0;
      }
      _open = at.seekable;
      _run();
    }, fireImmediately: true);
  }

  @override
  void didUpdateWidget(_MovingBars old) {
    super.didUpdateWidget(old);
    if (old.raw == widget.raw && listEquals(old.gains, widget.gains)) return;
    final before = Float32List.fromList(_response);
    _solve();
    // A bar that shows moves with the curve at once, down as well as up.
    for (var i = 0; i < spectrumBandCount; i++) {
      if (_heights[i] == 0) continue;
      _heights[i] =
          (_heights[i] + (_response[i] - before[i]) / spectrumBarRangeDb).clamp(
            0.0,
            1.0,
          );
    }
    _frame.value++;
  }

  void _solve() {
    final filters = widget.raw ? null : equalizerFilterGains(widget.gains);
    for (var i = 0; i < spectrumBandCount; i++) {
      _response[i] = filters == null
          ? 0
          : equalizerResponseDb(filters, spectrumBandHz(i));
    }
  }

  /// Starts the ticker for playback; it stops itself once the bars have
  /// fallen.
  void _run() {
    if (!_playing || _ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final dt = math.min(
      _longestFrame,
      (elapsed - _last).inMicroseconds / Duration.microsecondsPerSecond,
    );
    _last = elapsed;
    final playing = _playing;
    if (playing) {
      _ahead = math.min(_ahead + dt * _speed, _longestAhead * _speed);
      widget.spectrum.levelsAt(
        _reported +
            Duration(
              microseconds: (_ahead * Duration.microsecondsPerSecond).round(),
            ),
        _levels,
      );
    }
    var shown = false;
    for (var i = 0; i < spectrumBandCount; i++) {
      final target = playing
          ? math.max(_minHeight, spectrumBarHeight(_levels[i], _response[i], i))
          : 0.0;
      var next = spectrumBarFall(_heights[i], target, dt);
      if (!playing && next < _goneHeight) next = 0;
      _heights[i] = next;
      shown = shown || next > 0;
    }
    _frame.value++;
    if (!playing && !shown) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: EqualizerSpectrumPainter(
            heights: _heights,
            colors: [
              for (var zone = 0; zone < 3; zone++)
                (widget.off
                        ? scheme.onSurfaceVariant
                        : equalizerZoneColor(scheme, zone))
                    .withValues(alpha: 0.3),
            ],
            repaint: _frame,
          ),
        ),
      ),
    );
  }
}

/// One bar per band over the width of the plot, coloured like the curve.
class EqualizerSpectrumPainter extends CustomPainter {
  EqualizerSpectrumPainter({
    required this.heights,
    required this.colors,
    required Listenable repaint,
  }) : super(repaint: repaint);

  /// 0..1 per band; changed in place between frames.
  final Float32List heights;

  /// Low, middle, high.
  final List<Color> colors;

  Size? _size;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    if (_size != size) {
      _size = size;
      _paint.shader = LinearGradient(
        colors: colors,
        stops: const [0.25, 0.55, 0.85],
      ).createShader(Offset.zero & size);
    }
    final slot = size.width / heights.length;
    final bottom = size.height - equalizerPlotInset;
    final plot = bottom - equalizerPlotInset;
    for (var i = 0; i < heights.length; i++) {
      if (heights[i] <= 0) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            (i + 0.16) * slot,
            bottom - heights[i] * plot,
            slot * 0.68,
            heights[i] * plot,
          ),
          const Radius.circular(2.5),
        ),
        _paint,
      );
    }
  }

  @override
  bool shouldRepaint(EqualizerSpectrumPainter old) =>
      !listEquals(old.colors, colors) || old.heights != heights;
}
