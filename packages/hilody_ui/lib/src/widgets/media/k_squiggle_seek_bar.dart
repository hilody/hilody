import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'k_seek_band.dart';
import 'k_seek_frozen_time.dart';
import 'k_seek_gesture_area.dart';
import 'k_seek_skin.dart';
import 'seek_clock.dart';
import 'seek_colors.dart';
import 'seek_look.dart';
import 'squiggle_painter.dart';
import 'waveform_bars.dart';

/// The drawing of the squiggle seek bar (no input): a wavy played line, a
/// straight rest line and a thumb, centred in the height it is given and as
/// wide as `state.width`.
///
/// The wave drifts while [playing], flattens over 300 ms on pause and grows
/// back on play; with [KSquiggleMotion.still] or reduced motion it stands
/// still and full. With [KSquiggleMotion.music] and a [level] its height
/// follows the loudness; without one it drifts. With reduced motion it
/// stands still and ignores the level. No frames are scheduled while
/// paused and settled, and none while `TickerMode` is off.
///
/// [KSquiggleSeekBar] and the waveform bar's fallback both put this track
/// inside their own gesture area: it has no semantics or focus of its own.
class KSquiggleTrack extends StatefulWidget {
  const KSquiggleTrack({
    super.key,
    required this.state,
    this.look = const KSquiggleLook(),
    this.playing = false,
    this.level,
    this.headLevel,
  });

  final KSeekState state;
  final KSquiggleLook look;
  final bool playing;

  /// Loudness 0..1 at the position, for [KSquiggleMotion.music].
  final double? level;

  /// Loudness at the position or the finger, for the dot thumb's beat.
  final double? headLevel;

  @override
  State<KSquiggleTrack> createState() => _KSquiggleTrackState();
}

class _KSquiggleTrackState extends State<KSquiggleTrack>
    with SingleTickerProviderStateMixin {
  SeekClock? _liveClock;
  SeekClock? _frozenClock;
  double? _frozenTime;
  final _cache = SquigglePaintCache();

  SeekClock get _clock => _frozenClock ?? (_liveClock ??= SeekClock(this));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _frozenTime = KSeekFrozenTime.maybeOf(context);
    _configure();
  }

  @override
  void didUpdateWidget(KSquiggleTrack old) {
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
    final reduced =
        _frozenTime == null && MediaQuery.disableAnimationsOf(context);
    return SizedBox.expand(
      child: CustomPaint(
        painter: SquigglePainter(
          progress: widget.state.progress,
          look: widget.look,
          primary: colors.a,
          secondary: colors.b,
          surface: scheme.surface,
          cache: _cache,
          clock: _clock,
          showThumb: widget.state.seekable,
          level: reduced ? null : widget.level,
          headLevel: reduced ? null : widget.headLevel,
        ),
      ),
    );
  }
}

/// Squiggle seek bar: [KSquiggleTrack] in the 72 dp band with the input of
/// every seek bar (tap, drag, keys, hold bubble, drag-up cancel; see
/// [KSeekBand]). The time axis runs over the width minus [seekInset] at each
/// side, as the waveform bar's.
///
/// With [KSquiggleMotion.music] it reads the loudness at [position] from
/// [levels] (0..255, evenly spaced over [levelsDuration], the player's
/// [duration] when null); without levels it drifts.
class KSquiggleSeekBar extends StatefulWidget {
  const KSquiggleSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.track,
    this.look = const KSquiggleLook(),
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
  final KSquiggleLook look;
  final bool playing;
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

  /// A plugin skin around the track (null: none); the look's colours should
  /// be `skin.colours.track`.
  final KSeekSkinStyle? skin;
  final bool animateSkin;

  /// See [KSeekBand.skinBleed].
  final double skinBleed;

  @override
  State<KSquiggleSeekBar> createState() => _KSquiggleSeekBarState();
}

class _KSquiggleSeekBarState extends State<KSquiggleSeekBar> {
  // The contrast-stretched levels of the levels last given.
  Uint8List? _source;
  Uint8List? _contrast;

  double? _level(Duration position) {
    final levels = widget.levels;
    if (widget.look.motion != KSquiggleMotion.music || levels == null) {
      return null;
    }
    if (!identical(levels, _source)) {
      _source = levels;
      _contrast = waveformContrastLevels(levels);
    }
    final length = widget.levelsDuration ?? widget.duration;
    if (length == null) return null;
    return squiggleLevelAt(_contrast, position: position, length: length);
  }

  @override
  Widget build(BuildContext context) {
    final level = _level(widget.position);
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
      track: (context, inner) => KSquiggleTrack(
        state: inner,
        look: widget.look,
        playing: widget.playing,
        level: level,
        headLevel: _level((widget.duration ?? Duration.zero) * inner.progress),
      ),
    );
  }
}
