import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'k_seek_skin.dart';
import 'k_seek_state.dart';
import 'seek_clock.dart';
import 'skin_overlay_painter.dart';
import 'skin_particles.dart';

/// What a plugin skin adds around a seek track, inside the band: the track
/// moved to the skin's baseline with a glow, then a sprite thumb and
/// particles on top. It has no input and no semantics of its own: the host's
/// gesture area keeps both.
///
/// [track] already draws with the resolved colours (`colours.track`). The
/// layer clips to its own box (the band) so a glow, a particle or a thumb
/// never leaves it. [underlay] (the ★ fallback of a waveform bar) sits below
/// and is not moved. [inset] is the room each side of the time axis in this
/// box (0 when the host's box is already the inner one).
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
  });

  final KSeekSkinStyle style;

  /// The state of the box this layer fills (head x = inset + inner * progress).
  final KSeekState state;
  final Widget track;
  final Widget? underlay;
  final double inset;
  final bool playing;
  final bool animate;

  @override
  State<KSeekSkinLayer> createState() => _KSeekSkinLayerState();
}

class _KSeekSkinLayerState extends State<KSeekSkinLayer>
    with SingleTickerProviderStateMixin {
  late final SeekClock _clock = SeekClock(this);
  final SkinParticles _particles = SkinParticles();

  bool get _motion =>
      widget.animate && !MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _configure();
  }

  @override
  void didUpdateWidget(KSeekSkinLayer old) {
    super.didUpdateWidget(old);
    _configure();
  }

  void _configure() {
    final skin = widget.style.skin;
    final needsTime =
        _motion && (skin.emitter != null || (skin.thumb?.animated ?? false));
    _clock.configure(
      target: needsTime && widget.playing ? 1 : 0,
      usesTime: needsTime,
      instant: !needsTime,
    );
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  Widget _glow(KSeekSkin skin, Color colour) {
    final sigma = skin.glowSigma;
    if (sigma <= 0) return widget.track;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: ExcludeSemantics(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: sigma,
                sigmaY: sigma,
                tileMode: TileMode.decal,
              ),
              child: ColorFiltered(
                colorFilter: ColorFilter.mode(
                  colour.withValues(alpha: 0.9),
                  BlendMode.srcIn,
                ),
                child: widget.track,
              ),
            ),
          ),
        ),
        widget.track,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.style.skin;
    final colours = widget.style.colours;
    final motion = _motion;
    final hasOverlay = skin.thumb != null || skin.emitter != null;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ?widget.underlay,
          Transform.translate(
            offset: Offset(0, skin.baselineShift),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _glow(skin, colours.track.a),
                if (hasOverlay)
                  IgnorePointer(
                    child: ExcludeSemantics(
                      child: CustomPaint(
                        painter: SkinOverlayPainter(
                          skin: skin,
                          thumbTint: colours.thumbTint,
                          emitterTint: colours.emitterTint,
                          progress: widget.state.progress,
                          inset: widget.inset,
                          playing: widget.playing,
                          motion: motion,
                          showThumb: widget.state.seekable,
                          particles: _particles,
                          clock: _clock,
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
