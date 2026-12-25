import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'k_seek_gesture_area.dart';
import 'k_seek_skin.dart';
import 'k_seek_skin_layer.dart';
import 'k_seek_time_bubble.dart';
import 'skin_loudness.dart';
import 'waveform_bars.dart';

/// How far above the pointer-down point a drag is cancelled.
const double seekCancelUpDistance = 48;

/// How long a finger rests on the bar before the time bubble shows.
const Duration seekHoldDelay = Duration(milliseconds: 150);

/// [state] for a box [inset] narrower at each side: the time axis of a band
/// (x = [inset] is the start) maps onto the box's own width, so
/// `progress * width` of the result lands under the finger.
KSeekState insetSeekState(KSeekState state, double inset) => KSeekState(
  progress: state.progress,
  width: (state.width - 2 * inset).clamp(0.0, double.infinity),
  active: state.active,
  seekable: state.seekable,
  dragging: state.dragging,
  focused: state.focused,
  keyboardFocus: state.keyboardFocus,
  holding: state.holding,
  cancelling: state.cancelling,
  pointerFraction: state.pointerFraction,
);

/// The input and chrome of a Now Playing seek bar that has no waveform shapes
/// (squiggle, flat): the 72 dp band with the 6 dp insets, the gesture area
/// with hold and drag-up cancel, and the time bubble. [track] draws the look
/// from the state of the inner width, centred and clipped in the band.
class KSeekBand extends StatelessWidget {
  const KSeekBand({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    required this.track,
    this.trackId,
    this.onSeekStart,
    this.onSeekEnd,
    this.semanticLabel,
    this.semanticValue,
    this.keyStep = const Duration(seconds: 5),
    this.bubbleLabel,
    this.cancelLabel,
    this.onScrub,
    this.skin,
    this.playing = false,
    this.animateSkin = true,
    this.skinBleed = 0,
    this.levels,
    this.levelsDuration,
  }) : assert(skinBleed >= 0);

  final Duration position;
  final Duration? duration;

  /// Identity of the playing item (see [KSeekGestureArea.track]).
  final Object? trackId;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onSeekStart;
  final VoidCallback? onSeekEnd;
  final String? semanticLabel;
  final String? semanticValue;
  final Duration keyStep;

  /// Time text of the bubble; null: no bubble and no hold.
  final String Function(Duration at)? bubbleLabel;

  /// Text of the bubble while a drag cancels; null: no drag-up cancel.
  final String? cancelLabel;
  final ValueChanged<Duration?>? onScrub;

  /// A plugin skin drawn around [track] inside the band (null: none). [track]
  /// then draws with `skin.colours.track`.
  final KSeekSkinStyle? skin;

  /// The player is playing: a skin's thumb and particles run.
  final bool playing;

  /// False: a skin shows its paused frame and schedules no frame.
  final bool animateSkin;

  /// Horizontal room already included at each side of this box for the plugin
  /// skin layer to paint outside the inner band. The time axis, gesture area,
  /// focus ring, time bubble and built-in tracks stay inside the inner band.
  final double skinBleed;

  /// Raw waveform of the track, read only by a skin that follows the music,
  /// over [levelsDuration] ([duration] when null).
  final Uint8List? levels;
  final Duration? levelsDuration;

  /// Draws the look into a box as wide as the state it gets.
  final Widget Function(BuildContext context, KSeekState inner) track;

  Widget _band(BuildContext context, KSeekState state) {
    final inner = insetSeekState(state, seekInset);
    final style = skin;
    if (style == null) {
      // Built-in styles (including flat SparkPool) stay clipped to the inner
      // band even when the host provides skinBleed.
      return RepaintBoundary(
        child: ClipRect(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: seekInset),
            child: track(context, inner),
          ),
        ),
      );
    }
    final bleed = skinBleed;
    final outerInset = bleed + seekInset;
    final outerState = bleed <= 0 ? state : insetSeekState(state, -bleed);
    final drawn = Padding(
      padding: EdgeInsets.symmetric(horizontal: outerInset),
      child: track(context, inner),
    );
    // A skin clips at the outer band edge (inner band + skinBleed each side),
    // not at the inner box (the head x still runs over the inner width, hence
    // outerInset).
    final layer = RepaintBoundary(
      child: ClipRect(
        child: KSeekSkinLayer(
          style: style,
          state: outerState,
          inset: outerInset,
          playing: playing,
          animate: animateSkin,
          loudness: skinLoudnessAt(
            style,
            levels,
            progress: state.progress,
            duration: duration,
            levelsDuration: levelsDuration,
          ),
          track: drawn,
        ),
      ),
    );
    if (bleed <= 0) return layer;
    return OverflowBox(
      minWidth: outerState.width,
      maxWidth: outerState.width,
      minHeight: seekBandHeight,
      maxHeight: seekBandHeight,
      child: layer,
    );
  }

  Widget _withBubble(BuildContext context, KSeekState state) {
    final band = _band(context, state);
    final label = bubbleLabel;
    if (label == null) return band;
    return KSeekTimeBubble(
      state: state,
      duration: duration,
      label: label,
      cancelLabel: cancelLabel,
      horizontalInset: seekInset,
      child: band,
    );
  }

  @override
  Widget build(BuildContext context) {
    final area = KSeekGestureArea(
      position: position,
      duration: duration,
      track: trackId,
      onSeek: onSeek,
      onSeekStart: onSeekStart,
      onSeekEnd: onSeekEnd,
      semanticLabel: semanticLabel,
      semanticValue: semanticValue,
      keyStep: keyStep,
      height: seekBandHeight,
      horizontalInset: seekInset,
      cancelUpDistance: cancelLabel != null ? seekCancelUpDistance : null,
      holdDelay: bubbleLabel != null ? seekHoldDelay : null,
      onScrub: onScrub,
      focusRing: true,
      builder: _withBubble,
    );
    if (skinBleed <= 0) return area;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: skinBleed),
      child: area,
    );
  }
}
