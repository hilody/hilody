import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/playback_providers.dart';
import 'play_mark_for.dart';

/// Play/pause toggle bound to the player: a thin binding of [KPlayButton]. It
/// rebuilds only when `playing` or a loading flag flips and reads the
/// controller on tap, never while building. A tap while loading pauses. The
/// ring is held ([loadingVisibleProvider]); the label is not.
class PlayPauseButton extends ConsumerWidget {
  const PlayPauseButton({
    super.key,
    this.filled = false,
    this.iconSize,
    this.size,
    this.fill = 1,
    this.showLoading = true,
  });

  /// False where something around the button draws the loading: the button
  /// keeps its icon and only its label says it is loading.
  final bool showLoading;

  /// Primary filled button (the desktop player bar's main control).
  final bool filled;
  final double? iconSize;

  /// Width and height of the filled button when it must be bigger than the
  /// icon needs (the 72 dp button of Now Playing). The plain button is its
  /// icon plus padding and ignores it.
  final double? size;

  /// See [KPlayButton.fill].
  final double fill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final playing = ref.watch(isPlayingProvider);
    final loading = ref.watch(loadingShownProvider);
    return KPlayButton(
      playing: playing,
      loading: showLoading && ref.watch(loadingVisibleProvider),
      filled: filled,
      iconSize: iconSize,
      size: size,
      fill: fill,
      tooltip: loading
          ? l10n.playbackPauseLoading
          : playing
          ? l10n.playbackPause
          : l10n.playbackPlay,
      onPressed: () => ref.read(playerControllerProvider).playPause(),
    );
  }
}
