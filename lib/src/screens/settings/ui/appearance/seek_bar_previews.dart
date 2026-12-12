import 'dart:math' as math;
import 'dart:typed_data';

import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../playback/domain/seek_bar_options.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_paint.dart';
import '../../../../playback/ui/seek_bar_look.dart';

/// Where the card preview is drawn: 38 % of the track.
const double seekPreviewPosition = 0.38;

/// A style card is this tall and draws the whole seek band, as Now Playing
/// shows it, scaled down to fit.
const double seekPreviewHeight = 56;
const double seekPreviewScale = seekPreviewHeight / seekBandHeight;

const Duration _length = Duration(seconds: 100);
const int _levelCount = 200;

/// Loudness of the sample waveform: fixed and varied, so a preview never
/// changes between builds. The waveform of the pretend track is always there.
final Uint8List sampleSeekLevels = Uint8List.fromList([
  for (var i = 0; i < _levelCount; i++)
    (40 + 215 * (math.sin(i * 0.37) * math.cos(i * 0.11 + 1)).abs()).round(),
]);

/// One seek bar of [style] drawn with the given options, by the same widgets
/// as the real bar ([KWaveformSeekBar], [KSquiggleSeekBar] or
/// [KFlatStyledSeekBar]) over [levels] ([sampleSeekLevels] unless the caller
/// has the playing track's). The waveform is always ready, so the ★ fallback
/// track never shows here.
Widget buildSeekStyleBar({
  required SeekBarStyle style,
  required Duration position,
  required Duration duration,
  required ValueChanged<Duration> onSeek,
  WaveSeekOptions wave = WaveSeekOptions.defaults,
  SquiggleSeekOptions squiggle = SquiggleSeekOptions.defaults,
  StrandsSeekOptions strands = StrandsSeekOptions.defaults,
  FlatSeekOptions flat = FlatSeekOptions.defaults,
  SeekPaint paint = SeekPaint.defaults,
  KSeekColors? colors,
  bool playing = false,
  Uint8List? levels,
  String? semanticLabel,
  String? semanticValue,
  String Function(Duration at)? bubbleLabel,
  String? cancelLabel,
  ValueChanged<Duration?>? onScrub,
  VoidCallback? onSeekStart,
  VoidCallback? onSeekEnd,
}) {
  final shownLevels = levels ?? sampleSeekLevels;
  Widget waveBar(KSeekKind kind) {
    return KWaveformSeekBar(
      position: position,
      duration: duration,
      onSeek: onSeek,
      levels: shownLevels,
      status: KWaveformStatus.ready,
      kind: kind,
      look: waveLookOf(wave, paint, colors),
      semanticLabel: semanticLabel,
      semanticValue: semanticValue,
      bubbleLabel: bubbleLabel,
      cancelLabel: cancelLabel,
      onScrub: onScrub,
      onSeekStart: onSeekStart,
      onSeekEnd: onSeekEnd,
    );
  }

  Widget squiggleBar() {
    return KSquiggleSeekBar(
      position: position,
      duration: duration,
      onSeek: onSeek,
      look: squiggleLookOf(squiggle, paint, colors),
      playing: playing,
      levels: shownLevels,
      semanticLabel: semanticLabel,
      semanticValue: semanticValue,
      bubbleLabel: bubbleLabel,
      cancelLabel: cancelLabel,
      onScrub: onScrub,
      onSeekStart: onSeekStart,
      onSeekEnd: onSeekEnd,
    );
  }

  Widget strandsBar() {
    return KStrandsSeekBar(
      position: position,
      duration: duration,
      onSeek: onSeek,
      look: strandsLookOf(strands, paint, colors),
      playing: playing,
      levels: shownLevels,
      semanticLabel: semanticLabel,
      semanticValue: semanticValue,
      bubbleLabel: bubbleLabel,
      cancelLabel: cancelLabel,
      onScrub: onScrub,
      onSeekStart: onSeekStart,
      onSeekEnd: onSeekEnd,
    );
  }

  Widget flatBar() {
    return KFlatStyledSeekBar(
      position: position,
      duration: duration,
      onSeek: onSeek,
      look: flatLookOf(flat, paint, colors),
      playing: playing,
      semanticLabel: semanticLabel,
      semanticValue: semanticValue,
      bubbleLabel: bubbleLabel,
      cancelLabel: cancelLabel,
      onScrub: onScrub,
      onSeekStart: onSeekStart,
      onSeekEnd: onSeekEnd,
    );
  }

  return switch (style) {
    SeekBarStyle.bars => waveBar(KSeekKind.bars),
    SeekBarStyle.dots => waveBar(KSeekKind.dots),
    SeekBarStyle.line => waveBar(KSeekKind.line),
    SeekBarStyle.mirror => waveBar(KSeekKind.mirror),
    SeekBarStyle.squiggle => squiggleBar(),
    SeekBarStyle.strands => strandsBar(),
    SeekBarStyle.flat => flatBar(),
  };
}

/// A picture of one seek bar style on a style card, drawn at the options of
/// its group so styles compare at the same density and colour. It takes no
/// input and has no semantics. It schedules no frames of its own while
/// [playing] is false or [animate] is false (a card that is not the chosen
/// one draws its still frame); while both are true the squiggle drifts and the
/// flat effect runs through the bar's own animation (still under reduced
/// motion or a covered page).
class SeekStylePreview extends StatelessWidget {
  const SeekStylePreview({
    super.key,
    required this.style,
    this.wave = WaveSeekOptions.defaults,
    this.squiggle = SquiggleSeekOptions.defaults,
    this.strands = StrandsSeekOptions.defaults,
    this.flat = FlatSeekOptions.defaults,
    this.paint = SeekPaint.defaults,
    this.colors,
    this.playing = false,
    this.animate = true,
    this.scale = seekPreviewScale,
  });

  final SeekBarStyle style;
  final WaveSeekOptions wave;
  final SquiggleSeekOptions squiggle;
  final StrandsSeekOptions strands;
  final FlatSeekOptions flat;

  /// The shared Màu section ([paint]) and the colours it gives the painters
  /// ([colors], from `seekColoursOf`; null while every box follows the app).
  final SeekPaint paint;
  final KSeekColors? colors;
  final bool playing;

  /// False draws the still frame whatever [playing] says.
  final bool animate;

  /// Scale of the 72 dp band (the card's, unless a row asks for a smaller one).
  final double scale;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ExcludeFocus(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: KScaledBand(
              scale: scale,
              child: buildSeekStyleBar(
                style: style,
                position: _length * seekPreviewPosition,
                duration: _length,
                onSeek: (_) {},
                wave: wave,
                squiggle: squiggle,
                strands: strands,
                flat: flat,
                paint: paint,
                colors: colors,
                playing: playing && animate,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
