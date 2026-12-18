import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_style_draw.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../playback/state/seek_skin_providers.dart';
import '../../../../playback/ui/seek_bar_look.dart' show seekKindOf;
import '../../../../playback/ui/seek_style_render.dart';
import 'seek_bar_previews.dart'
    show sampleSeekLevels, seekPreviewPosition, seekPreviewScale;

const Duration _length = Duration(seconds: 100);

/// [draw] rendered for the page: the page colours, and for a plugin or skin
/// its decoded images as soon as they settle (until then the skin has none).
/// Reads the same providers Now Playing does, so a style looks the same here.
SeekStyleRender watchSeekRender(
  BuildContext context,
  WidgetRef ref,
  SeekStyleDraw draw,
) {
  final dpr = MediaQuery.devicePixelRatioOf(context);
  final plugin = draw.plugin;
  final skin = draw.skin;
  return renderSeekStyle(
    draw,
    paint: ref.watch(seekPaintProvider),
    scheme: Theme.of(context).colorScheme,
    decoded: plugin != null
        ? ref.watch(seekSkinProvider(seekSkinKey(plugin, dpr)))
        : skin != null
        ? ref.watch(seekSkinStyleProvider(seekSkinStyleKey(skin, dpr)))
        : null,
  );
}

/// One seek bar of [draw] (a built-in style or a plugin, options and colours
/// already resolved into [render]) over [levels] ([sampleSeekLevels] unless
/// given). The waveform is always ready, so the ★ track never shows here.
/// [animate] false draws the still frame of a skin.
Widget buildSeekDrawBar({
  required SeekStyleDraw draw,
  required SeekStyleRender render,
  required Duration position,
  required Duration duration,
  required ValueChanged<Duration> onSeek,
  bool playing = false,
  bool animate = true,
  double skinBleed = 0,
  Uint8List? levels,
  String? semanticLabel,
  String? semanticValue,
  String Function(Duration at)? bubbleLabel,
  String? cancelLabel,
  ValueChanged<Duration?>? onScrub,
}) {
  final shown = levels ?? sampleSeekLevels;
  return switch (draw.base) {
    SeekBarStyle.squiggle => KSquiggleSeekBar(
      position: position,
      duration: duration,
      onSeek: onSeek,
      look: render.squiggle(draw),
      skin: render.skin,
      animateSkin: animate,
      skinBleed: skinBleed,
      playing: playing,
      levels: shown,
      semanticLabel: semanticLabel,
      semanticValue: semanticValue,
      bubbleLabel: bubbleLabel,
      cancelLabel: cancelLabel,
      onScrub: onScrub,
    ),
    SeekBarStyle.strands => KStrandsSeekBar(
      position: position,
      duration: duration,
      onSeek: onSeek,
      look: render.strands(draw),
      skin: render.skin,
      animateSkin: animate,
      skinBleed: skinBleed,
      playing: playing,
      levels: shown,
      semanticLabel: semanticLabel,
      semanticValue: semanticValue,
      bubbleLabel: bubbleLabel,
      cancelLabel: cancelLabel,
      onScrub: onScrub,
    ),
    SeekBarStyle.flat => KFlatStyledSeekBar(
      position: position,
      duration: duration,
      onSeek: onSeek,
      look: render.flat(draw),
      skin: render.skin,
      animateSkin: animate,
      skinBleed: skinBleed,
      playing: playing,
      semanticLabel: semanticLabel,
      semanticValue: semanticValue,
      bubbleLabel: bubbleLabel,
      cancelLabel: cancelLabel,
      onScrub: onScrub,
    ),
    _ => KWaveformSeekBar(
      position: position,
      duration: duration,
      onSeek: onSeek,
      levels: shown,
      status: KWaveformStatus.ready,
      kind: seekKindOf(draw.base)!,
      look: render.wave(draw),
      skin: render.skin,
      animateSkin: animate,
      skinBleed: skinBleed,
      playing: playing,
      semanticLabel: semanticLabel,
      semanticValue: semanticValue,
      bubbleLabel: bubbleLabel,
      cancelLabel: cancelLabel,
      onScrub: onScrub,
    ),
  };
}

/// The picture of a style card or picker row for a plugin: its real bar with
/// its skin at the card's scale. Takes no input and has no semantics. Only
/// the chosen card passes [animate].
class SeekDrawPreview extends ConsumerWidget {
  const SeekDrawPreview({
    super.key,
    required this.draw,
    this.playing = false,
    this.animate = true,
    this.scale = seekPreviewScale,
  });

  final SeekStyleDraw draw;
  final bool playing;
  final bool animate;
  final double scale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final render = watchSeekRender(context, ref, draw);
    return ExcludeSemantics(
      child: ExcludeFocus(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: KScaledBand(
              scale: scale,
              child: buildSeekDrawBar(
                draw: draw,
                render: render,
                position: _length * seekPreviewPosition,
                duration: _length,
                onSeek: (_) {},
                playing: playing && animate,
                animate: animate,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
