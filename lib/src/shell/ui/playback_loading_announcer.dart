import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../media/domain/track_info.dart';
import '../../playback/state/playback_providers.dart';
import '../../playback/state/track_info_providers.dart';
import '../../playback/domain/playback_loading.dart';

/// Decides when a screen reader hears "Loading {title}": once when the
/// loading state is shown, again for another entry while it stays shown, and
/// never when sound comes. The player's own `shown` flag already counts the
/// 0.5 s of silence, so a fast start says nothing.
class PlaybackLoadingAnnouncer {
  PlaybackLoadingAnnouncer({required this.title, required this.say});

  /// The title of the current entry; null when it is not known (no word).
  final Future<String?> Function() title;
  final void Function(String title) say;

  /// The entry already announced in the current shown run.
  int? _announced;
  PlaybackLoading _latest = PlaybackLoading.none;

  /// Feed every loading value of the player.
  void onLoading(PlaybackLoading loading) {
    _latest = loading;
    if (!loading.shown) {
      _announced = null;
      return;
    }
    if (_announced == loading.entryId) return;
    _announced = loading.entryId;
    unawaited(_announce(loading));
  }

  Future<void> _announce(PlaybackLoading loading) async {
    final text = await title();
    // The wait ended, or another entry took over, while the title was read.
    if (text == null || !_latest.shown || _latest.entryId != loading.entryId) {
      return;
    }
    say(text);
  }
}

/// Longest wait for the title of the current track.
const _titleTimeout = Duration(seconds: 2);

/// The title of the track that is current now, or null when there is none or
/// it cannot be read in time. The info provider is auto-disposing and nothing
/// on screen is bound to it, so it is held open only for this read.
Future<String?> currentTrackTitle(WidgetRef ref) async {
  // The player's own stream replays its latest value; the provider may not
  // have one yet when nothing on screen watches it.
  final now = await ref.read(playerControllerProvider).nowPlaying.first;
  // The listener may have gone while the stream answered: `listenManual`
  // on a disposed ref throws.
  if (!ref.context.mounted) return null;
  final id = now.trackId;
  if (id == null) return null;
  final done = Completer<String?>();
  final sub = ref.listenManual<AsyncValue<TrackInfo?>>(trackInfoProvider(id), (
    _,
    next,
  ) {
    if (done.isCompleted) return;
    if (next.hasValue) done.complete(next.value?.title);
    if (next.hasError) done.complete(null);
  }, fireImmediately: true);
  try {
    return await done.future.timeout(_titleTimeout, onTimeout: () => null);
  } finally {
    sub.close();
  }
}
