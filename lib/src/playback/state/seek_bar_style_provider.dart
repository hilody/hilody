import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/state/settings_providers.dart';
import '../domain/seek_bar_options.dart';
import '../domain/seek_bar_style.dart';
import '../domain/seek_paint.dart';
import '../domain/seek_style_choice.dart';
import '../domain/seek_style_tuning.dart';

/// Read and write side of the seek bar style.
final seekBarStyleProvider = settingNotifierProvider(seekBarStyleSetting);

/// The style shown while the chosen one has no waveform to draw.
final seekBarFallbackProvider = settingNotifierProvider(seekBarFallbackSetting);

/// The stored style as a choice: a built-in kind or `plugin:<installId>`.
/// Same key as [seekBarStyleProvider], which only reads built-in names.
/// Screens that show or draw the style go through `resolvedSeekStyleProvider`.
final seekStyleChoiceProvider = settingNotifierProvider(seekStyleChoiceSetting);

/// The stored ★ as a choice (see [seekStyleChoiceProvider]).
final seekFallbackChoiceProvider = settingNotifierProvider(
  seekFallbackChoiceSetting,
);

/// The fallback style that is shown (and marked ★) on the style page. It is
/// the stored value until a stored style can be unreadable; every write still
/// compares against [seekBarFallbackProvider], never this one.
final seekBarFallbackShownProvider = Provider<SeekBarFallback>(
  (ref) => ref.watch(seekBarFallbackProvider),
);

/// Holds the per-style tuning. Writers use [update], which reads the state at
/// call time, so two quick writes to different styles both survive.
class SeekStyleTuningNotifier extends SettingNotifier<SeekStyleTuning> {
  SeekStyleTuningNotifier() : super(seekStyleTuningSetting);

  Future<void> update(SeekStyleTuning Function(SeekStyleTuning current) edit) =>
      set(edit(state));
}

/// What the user changed of each style (only values that differ from its
/// origin). Watch it through `select` with the helpers below.
final seekStyleTuningProvider =
    NotifierProvider<SeekStyleTuningNotifier, SeekStyleTuning>(
      SeekStyleTuningNotifier.new,
    );

/// Wave options of [style]; app defaults for a style that is no wave kind.
WaveSeekOptions waveOptionsOf(SeekStyleTuning tuning, SeekBarStyle style) =>
    tuning.waveOptions(style.name);

/// Squiggle options of [style] (the squiggle).
SquiggleSeekOptions squiggleOptionsOf(
  SeekStyleTuning tuning,
  SeekBarStyle style,
) => tuning.squiggleOptions(style.name);

/// Flat options of [style] (the flat bar).
FlatSeekOptions flatOptionsOf(SeekStyleTuning tuning, SeekBarStyle style) =>
    tuning.flatOptions(style.name);

/// The Màu section: fill mode and colour boxes shared by the built-in kinds.
final seekPaintProvider = settingNotifierProvider(seekPaintSetting);
