import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../domain/playback_loading.dart';
import '../state/playback_providers.dart';

/// True once the loading ring and text show (0.5 s of silence passed).
final loadingShownProvider = Provider<bool>(
  (ref) =>
      ref.watch(playbackLoadingProvider.select((l) => l.value?.shown ?? false)),
);

/// [loadingShownProvider] for what is drawn: once on, it stays for at least
/// [KMotion.loadingHold], so a song that starts just after the loading ring
/// appeared does not make it flash. Off at once when sound
/// is no longer wanted (pause, error, end). Labels read the true value.
final loadingVisibleProvider = Provider<bool>((ref) {
  ref.watch(_loadingHoldProvider);
  return ref
      .read(_loadingHoldProvider.notifier)
      .visible(
        shown: ref.watch(loadingShownProvider),
        playing: ref.watch(isPlayingProvider),
      );
});

/// The hold of [loadingVisibleProvider]; its state only counts ended holds.
/// The answer is computed, not set from a listener: a listener also runs while
/// widgets build (a covered page coming back), where no state may be set.
final _loadingHoldProvider = NotifierProvider<_LoadingHold, int>(
  _LoadingHold.new,
);

class _LoadingHold extends Notifier<int> {
  Timer? _hold;
  bool _visible = false;

  @override
  int build() {
    ref.onDispose(() => _hold?.cancel());
    return 0;
  }

  bool visible({required bool shown, required bool playing}) {
    if (!playing) {
      _hold?.cancel();
      _hold = null;
    } else if (shown && !_visible) {
      _hold = Timer(KMotion.loadingHold, () {
        _hold = null;
        state++;
      });
    }
    return _visible = shown || _hold != null;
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

/// Turning covers (the turntable's labels, the floating pill's) move: there is
/// a song and sound plays.
final coverTurningProvider = Provider<bool>(
  (ref) =>
      ref.watch(isPlayingProvider) &&
      !ref.watch(isWaitingForSoundProvider) &&
      ref.watch(hasCurrentTrackProvider),
);

/// The mark of a row's cover or number column. Only the [current] row asks
/// the player (play / pause and loading); any other row returns without
/// watching, so a state change rebuilds the one row that shows it.
///
/// Bars stand still ([KPlayMark.loading]) as soon as the player waits for
/// sound, before the loading ring of the play button shows.
KPlayMark playMarkFor(WidgetRef ref, {required bool current}) {
  if (!current) return KPlayMark.playing;
  if (!ref.watch(isPlayingProvider)) return KPlayMark.paused;
  return ref.watch(isWaitingForSoundProvider)
      ? KPlayMark.loading
      : KPlayMark.playing;
}

/// The semantic text of a row: "loading" while the loading ring shows on
/// the current row, "now playing" otherwise. Only the [current] row watches.
String currentRowLabel(
  WidgetRef ref, {
  required bool current,
  required String playingLabel,
  required String loadingLabel,
}) => current && ref.watch(loadingShownProvider) ? loadingLabel : playingLabel;
