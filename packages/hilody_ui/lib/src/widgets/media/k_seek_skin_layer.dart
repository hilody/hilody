import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'k_seek_frozen_time.dart';
import 'k_seek_skin.dart';
import 'k_seek_state.dart';
import 'scene_painter.dart';
import 'seek_clock.dart';
import 'skin_loudness.dart';
import 'skin_overlay_painter.dart';
import 'skin_particles.dart';

/// What a plugin skin adds around a seek track, inside the band: the track
/// moved to the skin's baseline with a glow, then a sprite thumb and
/// particles on top. It has no input and no semantics of its own: the host's
/// gesture area keeps both.
///
/// [track] already draws with the resolved colours (`colours.track`) and, for
/// a glow, a look with `glowSigma: skin.glowSigma` (each painter draws the
/// glow pass itself). The
/// layer clips to its own box (the band) so a glow, a particle or a thumb
/// never leaves it. A scene skin draws its pictures instead of a straight
/// [track], across the band: they do not move with the baseline. [underlay]
/// (the ★ fallback of a waveform bar) sits below and is not moved. [inset] is
/// the room each side of the time axis in this box (0 when the host's box is
/// already the inner one).
///
/// With [animate] false (a preview card that is not the chosen one) or
/// reduced motion the thumb shows its paused frame, no particle drops and no
/// frame is scheduled. A static skin schedules none either.
class KSeekSkinLayer extends StatefulWidget {
  const KSeekSkinLayer({
    super.key,
    required this.style,
    required this.state,
    required this.track,
    this.underlay,
    this.inset = 0,
    this.playing = false,
    this.animate = true,
    this.head,
    this.turn = 0,
    this.slope = 0,
    this.loudness,
  });

  final KSeekSkinStyle style;

  /// The state of the box this layer fills (head x = inset + inner * progress).
  final KSeekState state;
  final Widget track;
  final Widget? underlay;
  final double inset;
  final bool playing;
  final bool animate;

  /// Where the position lies on a track that is not straight; [inset] and the
  /// baseline then play no part.
  final Offset? head;

  /// Rotation of the thumb about [head].
  final double turn;

  /// Slope of the track at [head]: a bob moves across it.
  final double slope;

  /// Loudness 0..1 at the position (see [skinLoudnessAt]); null without a
  /// waveform.
  final double? loudness;

  @override
  State<KSeekSkinLayer> createState() => _KSeekSkinLayerState();
}

class _KSeekSkinLayerState extends State<KSeekSkinLayer>
    with SingleTickerProviderStateMixin {
  SeekClock? _liveClock;
  SeekClock? _frozenClock;
  double? _frozenTime;
  final SkinParticles _particles = SkinParticles();
  final SkinLoudness _music = SkinLoudness();

  SeekClock get _clock => _frozenClock ?? (_liveClock ??= SeekClock(this));

  bool get _motion =>
      widget.animate &&
      (_frozenTime != null || !MediaQuery.disableAnimationsOf(context));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _frozenTime = KSeekFrozenTime.maybeOf(context);
    _configure();
  }

  @override
  void didUpdateWidget(KSeekSkinLayer old) {
    super.didUpdateWidget(old);
    // Particles of another skin must not live on with the new image.
    if (!identical(
      old.style.skin.emitter?.image,
      widget.style.skin.emitter?.image,
    )) {
      _particles.clear();
    }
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
    final skin = widget.style.skin;
    final thumb = skin.thumb;
    // A one-frame picture needs the clock too when it bobs or sways.
    // A bar that cannot seek has no thumb and drops no particle, a bent one
    // none of an emitter along the bar.
    final emitter = skin.emitter;
    final needsTime =
        _motion &&
        widget.state.seekable &&
        ((emitter != null && !(emitter.overBar && widget.head != null)) ||
            (thumb != null &&
                (thumb.animated ||
                    capSkinMotion(thumb.bob, skinMaxBob) != null ||
                    capSkinMotion(thumb.sway, skinMaxSway) != null ||
                    // These move only with a waveform.
                    (widget.loudness != null &&
                        (capSkinBounce(thumb.bounce) != null ||
                            thumb.pulse > 0)))));
    (_liveClock ??= SeekClock(this)).configure(
      target: needsTime && widget.playing ? 1 : 0,
      usesTime: needsTime,
      // A waveform that goes away lets the thumb down instead of dropping it.
      instant: !_motion || !widget.state.seekable,
      rest: _rest(),
    );
  }

  /// A thumb that only bobs or sways is slow: a frame is due when its fastest
  /// point has moved one pixel. Zero (every frame) for anything else and while
  /// dragging.
  Duration _rest() {
    final thumb = widget.style.skin.thumb;
    final emitter = widget.style.skin.emitter;
    if (thumb == null ||
        widget.state.dragging ||
        thumb.animated ||
        (emitter != null && !(emitter.overBar && widget.head != null)) ||
        capSkinBounce(thumb.bounce) != null ||
        thumb.pulse > 0) {
      return Duration.zero;
    }
    final size = capSkinThumbSize(thumb.size);
    final ax = thumb.anchor.dx.clamp(0.0, 1.0);
    final ay = thumb.anchor.dy.clamp(0.0, 1.0);
    // The corner farthest from the anchor, which the sway turns about.
    final reach = Offset(
      math.max(ax, 1 - ax) * size.width,
      math.max(ay, 1 - ay) * size.height,
    ).distance;
    double peak(KSkinMotion? motion, double max) {
      final capped = capSkinMotion(motion, max);
      return capped == null ? 0 : 2 * math.pi * capped.amount / capped.seconds;
    }

    // Pixels per second.
    final speed =
        (peak(thumb.bob, skinMaxBob) +
            peak(thumb.sway, skinMaxSway) * math.pi / 180 * reach) *
        MediaQuery.devicePixelRatioOf(context);
    if (speed <= 0) return Duration.zero;
    final seconds = math.min(1 / speed, 0.2);
    // Under two frames of a 60 Hz screen a rest saves nothing worth a step of
    // two pixels.
    return seconds < 1 / 30
        ? Duration.zero
        : Duration(microseconds: (seconds * 1e6).round());
  }

  @override
  void dispose() {
    _liveClock?.dispose();
    _frozenClock?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.style.skin;
    final colours = widget.style.colours;
    final motion = _motion;
    final hasOverlay = skin.thumb != null || skin.emitter != null;
    final straight = widget.head == null;
    final scene = straight ? skin.scene : null;
    final showTrack = !straight || (skin.scene == null && !skin.scenePending);
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ?widget.underlay,
          if (scene != null)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: widget.inset),
              child: RepaintBoundary(
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: CustomPaint(
                      painter: ScenePainter(
                        scene: scene,
                        restTint: colours.sceneRest,
                        progress: widget.state.progress.clamp(0.0, 1.0),
                        seekable: widget.state.seekable,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(0, widget.head == null ? skin.baselineShift : 0),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (showTrack) widget.track,
                if (hasOverlay)
                  RepaintBoundary(
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: CustomPaint(
                          painter: SkinOverlayPainter(
                            skin: skin,
                            thumbTint: colours.thumbTint,
                            emitterTint: colours.emitterTint,
                            thumbRecolor: colours.recolor,
                            progress: widget.state.progress,
                            inset: widget.inset,
                            head: widget.head,
                            turn: widget.turn,
                            slope: widget.slope,
                            loudness: widget.loudness,
                            music: _music,
                            playing: widget.playing,
                            motion: motion,
                            showThumb: widget.state.seekable,
                            particles: _particles,
                            clock: _clock,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
