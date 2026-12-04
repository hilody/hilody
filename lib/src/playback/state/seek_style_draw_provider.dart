import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/seek_style_draw.dart';
import 'installed_seek_styles_provider.dart';
import 'seek_bar_style_provider.dart';

/// The main style as drawn: options with the plugin's origin, the user's
/// changes and the locks applied, and the colour source. Null while the
/// installed plugins still load and the stored style is a plugin (the band is
/// held, nothing is drawn or decoded). Compared by value, so only a change
/// of this style's own tuning notifies.
final seekMainDrawProvider = Provider<SeekStyleDraw?>((ref) {
  final shown = ref.watch(resolvedSeekStyleProvider.select((r) => r.shownMain));
  if (shown == null) return null;
  return seekStyleDrawOf(shown, ref.watch(seekStyleTuningProvider));
});

/// The ★ style as drawn while a song has no waveform (see
/// [seekMainDrawProvider]); null while a stored plugin ★ is still pending.
final seekFallbackDrawProvider = Provider<SeekStyleDraw?>((ref) {
  final shown = ref.watch(
    resolvedSeekStyleProvider.select((r) => r.shownFallback),
  );
  if (shown == null) return null;
  return seekStyleDrawOf(shown, ref.watch(seekStyleTuningProvider));
});
