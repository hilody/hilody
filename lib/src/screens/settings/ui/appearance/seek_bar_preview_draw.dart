import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_style_draw.dart';
import '../../../../playback/domain/waveform.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/player_ready.dart';
import '../../../../playback/state/seek_skin_random_provider.dart';
import '../../../../playback/state/seek_style_draw_provider.dart';
import '../../../../playback/state/waveform_providers.dart';

/// What the "Xem trước" bar draws: the style in use ([draw], a built-in or a
/// plugin; what the resolver shows, so an unreadable plugin is Vạch), over
/// the playing track's [levels] or the sample, or the ★ style when the
/// playing track has no waveform ([fallbackShown]). A null [draw] is pending:
/// the stored style is a plugin and the installed plugins still load.
class SeekPreviewDraw {
  const SeekPreviewDraw({this.draw, this.levels, this.fallbackShown = false});

  final SeekStyleDraw? draw;

  /// Waveform of the playing track when it is ready; null draws the sample.
  final Uint8List? levels;

  /// The chosen style needs a waveform and the playing track settled with
  /// none, so the ★ style stands in.
  final bool fallbackShown;

  @override
  bool operator ==(Object other) =>
      other is SeekPreviewDraw &&
      other.draw == draw &&
      identical(other.levels, levels) &&
      other.fallbackShown == fallbackShown;

  @override
  int get hashCode => Object.hash(draw, levels, fallbackShown);
}

SeekPreviewDraw _previewDrawFor(
  Ref ref,
  SeekStyleDraw? main, {
  bool waitForPlayer = false,
}) {
  if (main == null) return const SeekPreviewDraw();
  final plain = SeekPreviewDraw(draw: main);
  if (!main.needsWaveform) return plain;
  if (waitForPlayer && !ref.watch(playerCreatedProvider)) return plain;
  final entry = ref.watch(nowPlayingProvider.select((n) => n.value?.entryId));
  if (entry == null) return plain;
  final view = ref.watch(waveformProvider).value;
  // A view of another entry is no decision about this track.
  if (view == null || view.entryId != entry) return plain;
  return switch (view.status) {
    WaveformStatus.computing => plain,
    WaveformStatus.ready => SeekPreviewDraw(draw: main, levels: view.levels),
    // Only a wave base is replaced; the squiggle that follows the music stays
    // the squiggle and drifts, as the real bar does.
    WaveformStatus.none when waveSeekBarStyles.contains(main.base) => () {
      final star = ref.watch(seekFallbackDrawProvider);
      return star == null
          ? plain
          : SeekPreviewDraw(draw: star, fallbackShown: true);
    }(),
    WaveformStatus.none => plain,
  };
}

/// Follows the current track: nothing playing, or a track whose waveform is
/// still being decided, draws the sample; a track with a waveform draws it; a
/// track with a **settled** "no waveform" draws the ★ style when the style in
/// use is on a wave base. Only a style that needs a waveform watches it, so
/// the decoder never runs for a flat bar unless its skin follows the music.
final seekPreviewDrawProvider = Provider.autoDispose<SeekPreviewDraw>(
  (ref) => _previewDrawFor(ref, ref.watch(seekMainDrawProvider)),
);

/// Variant of [seekPreviewDrawProvider] for `SeekBarSkinsPage` that follows
/// random-per-song picks while waiting for player creation before touching the
/// waveform stream.
final seekSkinsPreviewDrawProvider = Provider.autoDispose<SeekPreviewDraw>(
  (ref) => _previewDrawFor(
    ref,
    ref.watch(seekRandomMainDrawProvider),
    waitForPlayer: true,
  ),
);
