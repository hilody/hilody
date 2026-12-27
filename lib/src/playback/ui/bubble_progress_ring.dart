import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/playback_position_provider.dart';

/// The progress of the song as a ring around [child]. It listens to the
/// position and repaints by itself: nothing is rebuilt as the song plays, and
/// a paused song asks for no frame.
class BubbleProgressRing extends ConsumerStatefulWidget {
  const BubbleProgressRing({super.key, required this.child});

  static const double diameter = 40;

  final Widget child;

  @override
  ConsumerState<BubbleProgressRing> createState() => _BubbleProgressRingState();
}

class _BubbleProgressRingState extends ConsumerState<BubbleProgressRing> {
  /// Half a dp of the ring; a smaller move is not worth a frame.
  static const double _step = 0.5 / (math.pi * BubbleProgressRing.diameter);

  final _share = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    ref.listenManual(playbackPositionProvider, (_, next) {
      final now = next.value;
      final total = now?.seekDuration?.inMilliseconds ?? 0;
      final share = total > 0
          ? (now!.position.inMilliseconds / total).clamp(0.0, 1.0)
          : 0.0;
      if (share == 0 || (share - _share.value).abs() >= _step) {
        _share.value = share;
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _share.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      alignment: Alignment.center,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            size: const Size.square(BubbleProgressRing.diameter),
            painter: BubbleRingPainter(
              _share,
              track: scheme.outlineVariant,
              done: scheme.primary,
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class BubbleRingPainter extends CustomPainter {
  BubbleRingPainter(this.share, {required this.track, required this.done})
    : super(repaint: share);

  static const double _width = 2;

  /// From 0 to 1 of the song.
  final ValueListenable<double> share;
  final Color track;
  final Color done;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = (Offset.zero & size).deflate(_width / 2);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _width
      ..color = track;
    canvas.drawOval(ring, line);
    canvas.drawArc(
      ring,
      -math.pi / 2,
      2 * math.pi * share.value,
      false,
      line
        ..strokeCap = StrokeCap.round
        ..color = done,
    );
  }

  @override
  bool shouldRepaint(BubbleRingPainter old) =>
      old.share != share || old.track != track || old.done != done;
}
