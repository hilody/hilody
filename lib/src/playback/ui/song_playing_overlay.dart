import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../state/playback_providers.dart';

/// Over the cover of the playing track (rows and grid cards): a 45 % scrim
/// with the white equalizer, or the play glyph while paused. Only this
/// widget watches play / pause; the drawing is [KPlayingOverlay].
class SongPlayingOverlay extends ConsumerWidget {
  const SongPlayingOverlay({super.key, required this.radius});

  final BorderRadius radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) => KPlayingOverlay(
    mark: ref.watch(isPlayingProvider) ? KPlayMark.playing : KPlayMark.paused,
    radius: radius,
  );
}
