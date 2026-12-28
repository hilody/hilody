import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../domain/playback_loading.dart';
import '../state/playback_providers.dart';

/// True once the loading shape and text show (0.5 s of silence passed).
final loadingShownProvider = Provider<bool>(
  (ref) =>
      ref.watch(playbackLoadingProvider.select((l) => l.value?.shown ?? false)),
);

/// [loadingShownProvider] for what is drawn: once on, it stays for at least
/// one shape step ([KMotion.loadingShape]), so a song that starts just after
/// the loading shape appeared does not make it flash. Off at once when sound
/// is no longer wanted (pause, error, end). Labels read the true value.
final loadingVisibleProvider = NotifierProvider<_LoadingVisible, bool>(
  _LoadingVisible.new,
);

class _LoadingVisible extends Notifier<bool> {
  @override
  bool build() {
    Timer? hold;
    void start() => hold = Timer(KMotion.loadingShape, () {
      hold = null;
      if (!ref.read(loadingShownProvider)) state = false;
    });
    ref.onDispose(() => hold?.cancel());
    ref.listen(loadingShownProvider, (_, shown) {
      if (!shown) {
        if (hold == null) state = false;
      } else if (!state) {
        state = true;
        start();
      }
    });
    ref.listen(isPlayingProvider, (_, playing) {
      if (playing) return;
      hold?.cancel();
      hold = null;
      state = false;
    });
    if (!ref.read(loadingShownProvider)) return false;
    start();
    return true;
  }
}

/// True from the first moment the player waits for sound (before it is
/// shown): bars and moving seek styles stand still.
final isWaitingForSoundProvider = Provider<bool>(
  (ref) => ref.watch(
    playbackLoadingProvider.select(
      (l) => (l.value?.kind ?? LoadingKind.none) != LoadingKind.none,
    ),
  ),
);

/// The mark of a row's cover or number column. Only the [current] row asks
/// the player (play / pause and loading); any other row returns without
/// watching, so a state change rebuilds the one row that shows it.
///
/// Bars stand still ([KPlayMark.loading]) as soon as the player waits for
/// sound, before the loading shape of the play button shows.
KPlayMark playMarkFor(WidgetRef ref, {required bool current}) {
  if (!current) return KPlayMark.playing;
  if (!ref.watch(isPlayingProvider)) return KPlayMark.paused;
  return ref.watch(isWaitingForSoundProvider)
      ? KPlayMark.loading
      : KPlayMark.playing;
}

/// The semantic text of a row: "loading" while the loading shape shows on
/// the current row, "now playing" otherwise. Only the [current] row watches.
String currentRowLabel(
  WidgetRef ref, {
  required bool current,
  required String playingLabel,
  required String loadingLabel,
}) => current && ref.watch(loadingShownProvider) ? loadingLabel : playingLabel;
