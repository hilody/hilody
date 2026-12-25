import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'k_seek_band.dart';
import 'k_seek_frozen_time.dart';
import 'k_seek_gesture_area.dart';
import 'k_seek_skin.dart';
import 'seek_clock.dart';
import 'seek_colors.dart';
import 'seek_look.dart';
import 'strands_painter.dart';
import 'waveform_bars.dart';

/// The drawing of the multi-strand sine wave seek bar (no input): 2–4
/// interwoven strands centred in the given height and as wide as `state.width`.
///
/// The strands drift while [playing] and settle smoothly to 72 % amplitude
/// over 300 ms on pause while [SeekClock] stops at energy 0 (0 frames
/// scheduled once settled). With [KSquiggleMotion.still] or reduced motion
/// they stand still at full height.
///
/// [KStrandsSeekBar] and the waveform bar's fallback both place this track
/// inside their own gesture area: it has no semantics or focus of its own.
class KStrandsTrack extends StatefulWidget {
  const KStrandsTrack({
    super.key,
    required this.state,
    this.look = const KStrandsLook(),
    this.playing = false,
    this.levels,
    this.duration,
    this.levelsDuration,
  });

  final KSeekState state;
  final KStrandsLook look;
  final bool playing;

  /// Contrast-stretched levels (0..255), or null when unavailable.
  final Uint8List? levels;
  final Duration? duration;
  final Duration? levelsDuration;

  @override
  State<KStrandsTrack> createState() => _KStrandsTrackState();
}

class _KStrandsTrackState extends State<KStrandsTrack>
    with SingleTickerProviderStateMixin {
  SeekClock? _liveClock;
  SeekClock? _frozenClock;
  double? _frozenTime;
  final _cache = StrandsPaintCache();

  SeekClock get _clock => _frozenClock ?? (_liveClock ??= SeekClock(this));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _frozenTime = KSeekFrozenTime.maybeOf(context);
    _configure();
  }

  @override
  void didUpdateWidget(KStrandsTrack old) {
    super.didUpdateWidget(old);
    _configure();
  }

  void _configure() {
    final frozen = _frozenTime;
    if (frozen != null) {
      _liveClock?.configure(target: 0, usesTime: false, instant: true);
      if (_frozenClock == null || _frozenClock!.time != frozen) {
        _frozenClock?.dispose();
        _frozenClock = SeekClock.frozen(frozen);
      }
      return;
    }
    if (_frozenClock != null) {
      _frozenClock!.dispose();
      _frozenClock = null;
    }
    final still =
        widget.look.motion == KSquiggleMotion.still ||
        MediaQuery.disableAnimationsOf(context);
    (_liveClock ??= SeekClock(this)).configure(
      target: still || widget.playing ? 1 : 0,
      usesTime: !still,
      instant: still,
    );
  }

  @override
  void dispose() {
    _liveClock?.dispose();
    _frozenClock?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = resolveSeekColors(widget.look.colors, scheme);
    final reduceMotion =
        _frozenTime == null && MediaQuery.disableAnimationsOf(context);
    final durUs = widget.duration?.inMicroseconds ?? 0;
    final lvlDurUs =
        (widget.levelsDuration ?? widget.duration)?.inMicroseconds ?? 0;
    return SizedBox.expand(
      child: CustomPaint(
        painter: StrandsPainter(
          progress: widget.state.progress,
          look: widget.look,
          primary: colors.a,
          secondary: colors.b,
          surface: scheme.surface,
          cache: _cache,
          clock: _clock,
          showThumb: widget.state.seekable,
          playing: widget.playing,
          reduceMotion: reduceMotion,
          levels: widget.levels,
          durationUs: durUs,
          levelsDurationUs: lvlDurUs,
        ),
      ),
    );
  }
}

/// Multi-strand sine wave seek bar: [KStrandsTrack] inside the 72 dp
/// [KSeekBand] with the input and skin layer of every seek bar.
///
/// With [KSquiggleMotion.music] it contrast-stretches raw [levels] (0..255,
/// evenly spaced over [levelsDuration], falling back to [duration]) and uses
/// them as the spatial amplitude envelope along X; without levels it drifts.
class KStrandsSeekBar extends StatefulWidget {
  const KStrandsSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.track,
    this.look = const KStrandsLook(),
    this.playing = false,
    this.levels,
    this.levelsDuration,
    this.onSeekStart,
    this.onSeekEnd,
    this.semanticLabel,
    this.semanticValue,
    this.keyStep = const Duration(seconds: 5),
    this.bubbleLabel,
    this.cancelLabel,
    this.onScrub,
    this.skin,
    this.animateSkin = true,
    this.skinBleed = 0,
  });

  final Duration position;
  final Duration? duration;

  /// Identity of the playing item (see [KSeekGestureArea.track]).
  final Object? track;
  final ValueChanged<Duration> onSeek;
  final KStrandsLook look;
  final bool playing;

  /// Raw waveform levels (0..255); contrast-stretched internally.
  final Uint8List? levels;
  final Duration? levelsDuration;
  final VoidCallback? onSeekStart;
  final VoidCallback? onSeekEnd;
  final String? semanticLabel;
  final String? semanticValue;
  final Duration keyStep;
  final String Function(Duration at)? bubbleLabel;
  final String? cancelLabel;
  final ValueChanged<Duration?>? onScrub;

  /// A plugin skin around the track (null: none); mounted once by [KSeekBand].
  final KSeekSkinStyle? skin;
  final bool animateSkin;

  /// See [KSeekBand.skinBleed].
  final double skinBleed;

  @override
  State<KStrandsSeekBar> createState() => _KStrandsSeekBarState();
}

class _KStrandsSeekBarState extends State<KStrandsSeekBar> {
  Uint8List? _source;
  Uint8List? _contrast;

  Uint8List? _contrastLevels() {
    final levels = widget.levels;
    if (widget.look.motion != KSquiggleMotion.music || levels == null) {
      _source = null;
      _contrast = null;
      return null;
    }
    if (!identical(levels, _source)) {
      _source = levels;
      _contrast = waveformContrastLevels(levels);
    }
    return _contrast;
  }

  @override
  Widget build(BuildContext context) {
    final contrast = _contrastLevels();
    return KSeekBand(
      position: widget.position,
      duration: widget.duration,
      trackId: widget.track,
      onSeek: widget.onSeek,
      onSeekStart: widget.onSeekStart,
      onSeekEnd: widget.onSeekEnd,
      semanticLabel: widget.semanticLabel,
      semanticValue: widget.semanticValue,
      keyStep: widget.keyStep,
      bubbleLabel: widget.bubbleLabel,
      cancelLabel: widget.cancelLabel,
      onScrub: widget.onScrub,
      skin: widget.skin,
      playing: widget.playing,
      animateSkin: widget.animateSkin,
      skinBleed: widget.skinBleed,
      levels: widget.levels,
      levelsDuration: widget.levelsDuration,
      track: (context, inner) => KStrandsTrack(
        state: inner,
        look: widget.look,
        playing: widget.playing,
        levels: contrast,
        duration: widget.duration,
        levelsDuration: widget.levelsDuration,
      ),
    );
  }
}
