import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Color;

import '../../../../platform/domain/system_accent.dart';
import '../../../../playback/state/playing_cover_colors.dart';

/// Up to three different colours of the playing cover, none when nothing plays
/// or the cover has none.
List<Color> playingCoverSuggestions(WidgetRef ref) =>
    <Color>{...?ref.read(playingCoverColorsProvider).palette}.take(3).toList();

/// The system wallpaper colour, only while the platform gives one (never the
/// stored one of an earlier launch).
Color? systemAccentColor(SystemAccentState accent) => switch (accent) {
  SystemAccentAvailable(:final argb) => Color(argb),
  _ => null,
};
