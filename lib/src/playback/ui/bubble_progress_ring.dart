import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/playback_views.dart';
import '../state/playback_position_provider.dart';
import '../state/playback_providers.dart';
import 'play_mark_for.dart';

/// How far the song is, 0 to 1; 0 while its length is not known.
double ringShare(PlaybackPosition? at) {
  final total = at?.seekDuration?.inMilliseconds ?? 0;
  return total > 0
      ? (at!.position.inMilliseconds / total).clamp(0.0, 1.0)
      : 0.0;
}

/// The progress of the song as a ring around [child]; while the song loads the
/// ring says so. It listens to the player and repaints by itself: nothing is
/// rebuilt as the song plays, and a paused song asks for no frame.
class BubbleProgressRing extends ConsumerStatefulWidget {
  const BubbleProgressRing({super.key, required this.child});

  static const double diameter = 40;

  final Widget child;

  @override
  ConsumerState<BubbleProgressRing> createState() => _BubbleProgressRingState();
}

class _BubbleProgressRingState extends ConsumerState<BubbleProgressRing>
    with SingleTickerProviderStateMixin {
  /// Half a dp of the ring; a smaller move is not worth a frame.
  static const double _step = 0.5 / (math.pi * BubbleProgressRing.diameter);

  late final KRingArcMotion _arc;
  double _share = 0;
  int? _entry;

  @override
  void initState() {
    super.initState();
    _arc = KRingArcMotion(this);
    ref.listenManual(playbackPositionProvider, (_, next) {
      final now = next.value;
      final share = ringShare(now);
      final entry = now?.entryId;
      final newSong = entry != null && _entry != null && entry != _entry;
      _entry = entry ?? _entry;
      if (newSong || share == 0 || (share - _share).abs() >= _step) {
        _share = share;
        _arc.progress(share, newSong: newSong);
      }
    }, fireImmediately: true);
    ref.listenManual(loadingVisibleProvider, (_, _) => _syncLoading());
    ref.listenManual(isPlayingProvider, (_, playing) {
      if (!playing) _arc.snap();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _arc.still = MediaQuery.disableAnimationsOf(context);
    _syncLoading();
  }

  void _syncLoading() {
    if (ref.read(loadingVisibleProvider)) {
      _arc.load();
    } else if (ref.read(isPlayingProvider)) {
      _arc.land();
    } else {
      _arc.snap();
    }
  }

  @override
  void dispose() {
    _arc.dispose();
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
            painter: KRingArcPainter(
              _arc,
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
