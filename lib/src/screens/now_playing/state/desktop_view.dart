import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The three views of the desktop Now Playing: the cover column beside the
/// lyrics (split), the lyrics alone under a bottom strip, or the cover alone.
enum NowPlayingViewMode {
  split,
  lyricsOnly,
  coverOnly;

  /// The mode the view button and `V` go to from this one.
  NowPlayingViewMode get next => values[(index + 1) % values.length];
}

/// The view of the desktop Now Playing. Kept for the session, so the choice
/// survives closing and reopening; a new container starts in the split view.
class NowPlayingViewModeNotifier extends Notifier<NowPlayingViewMode> {
  @override
  NowPlayingViewMode build() => NowPlayingViewMode.split;

  void cycle() => state = state.next;

  void show(NowPlayingViewMode mode) => state = mode;
}

final nowPlayingViewModeProvider =
    NotifierProvider<NowPlayingViewModeNotifier, NowPlayingViewMode>(
      NowPlayingViewModeNotifier.new,
    );
