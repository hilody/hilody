import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/waveform.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../playback/state/waveform_providers.dart';
import 'seek_bar_fallback_picker.dart' show seekFallbackStyle;

/// What the "Xem trước" bar draws: the chosen [style] (sample waveform), or
/// the playing track's [levels], or the ★ style when the playing track has no
/// waveform ([fallbackShown]).
class SeekPreviewDraw {
  const SeekPreviewDraw({
    required this.style,
    this.levels,
    this.fallbackShown = false,
  });

  /// The style to draw: the chosen one, or the ★ style when [fallbackShown].
  final SeekBarStyle style;

  /// Waveform of the playing track when it is ready; null draws the sample.
  final Uint8List? levels;

  /// The chosen style needs a waveform and the playing track settled with
  /// none, so the ★ style stands in.
  final bool fallbackShown;

  @override
  bool operator ==(Object other) =>
      other is SeekPreviewDraw &&
      other.style == style &&
      identical(other.levels, levels) &&
      other.fallbackShown == fallbackShown;

  @override
  int get hashCode => Object.hash(style, levels, fallbackShown);
}

/// Follows the current track: nothing playing, or a track whose waveform is
/// still being decided, draws the sample; a track with a waveform draws it; a
/// track with a **settled** "no waveform" draws the ★ style when the chosen
/// style is a wave kind. Only a style that needs a waveform watches it, so the
/// decoder never runs for a flat bar.
final seekPreviewDrawProvider = Provider.autoDispose<SeekPreviewDraw>((ref) {
  final chosen = ref.watch(seekBarStyleProvider);
  final squiggle = ref.watch(
    seekStyleTuningProvider.select((t) => squiggleOptionsOf(t, chosen)),
  );
  final plain = SeekPreviewDraw(style: chosen);
  if (!needsWaveform(chosen, squiggle)) return plain;
  final entry = ref.watch(nowPlayingProvider.select((n) => n.value?.entryId));
  if (entry == null) return plain;
  final view = ref.watch(waveformProvider).value;
  // A view of another entry is no decision about this track.
  if (view == null || view.entryId != entry) return plain;
  return switch (view.status) {
    WaveformStatus.computing => plain,
    WaveformStatus.ready => SeekPreviewDraw(style: chosen, levels: view.levels),
    // Only a wave kind is replaced; the squiggle that follows the music stays
    // the squiggle and drifts, as the real bar does.
    WaveformStatus.none when waveSeekBarStyles.contains(chosen) =>
      SeekPreviewDraw(
        style: seekFallbackStyle(ref.watch(seekBarFallbackShownProvider)),
        fallbackShown: true,
      ),
    WaveformStatus.none => plain,
  };
});
