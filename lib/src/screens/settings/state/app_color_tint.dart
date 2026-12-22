import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Color, ColorScheme;

import '../../../playback/state/playing_cover_colors.dart';
import 'app_color_settings.dart';

/// Tint of the player surfaces (Now Playing, its lyrics and queue, the player
/// bar): the playing cover's palette when the app colour follows the cover,
/// else the app colours in [scheme]. The cover is not watched in that case.
({List<Color>? palette, bool loading}) watchNowPlayingTint(
  WidgetRef ref,
  ColorScheme scheme,
) {
  final kind = ref.watch(appColorConfigProvider.select((c) => c.kind));
  if (kind != AppColorKind.cover) {
    return (palette: [scheme.primary, scheme.tertiary], loading: false);
  }
  final cover = ref.watch(playingCoverColorsProvider);
  return (palette: cover.palette, loading: cover.isPending);
}
