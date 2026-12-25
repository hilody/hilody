import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'playback_providers.dart';

/// State of the Now Playing panel. It lives with the playback state
/// (not in `shell/`) because the shell, the screens and the player bar all
/// open and close it.
class NowPlayingPanelState {
  const NowPlayingPanelState({
    this.open = false,
    this.covered = false,
    this.queue = false,
    this.instant = false,
  }) : assert(!queue || open);

  /// The panel is wanted open (it may still be animating in).
  final bool open;

  /// The panel fully covers the left region, so the region goes offstage.
  /// Only the overlay sets it, once it is fully open.
  final bool covered;
  final bool queue;

  /// The last open / close asked to skip its animation (a restore, not a
  /// user gesture).
  final bool instant;

  NowPlayingPanelState copyWith({
    bool? open,
    bool? covered,
    bool? queue,
    bool? instant,
  }) => NowPlayingPanelState(
    open: open ?? this.open,
    covered: covered ?? this.covered,
    queue: queue ?? this.queue,
    instant: instant ?? false,
  );

  @override
  bool operator ==(Object other) =>
      other is NowPlayingPanelState &&
      other.open == open &&
      other.covered == covered &&
      other.queue == queue &&
      other.instant == instant;

  @override
  int get hashCode => Object.hash(open, covered, queue, instant);
}

/// Opens and closes the Now Playing panel.
class NowPlayingPanel extends Notifier<NowPlayingPanelState> {
  ProviderSubscription<bool>? _awaited;

  @override
  NowPlayingPanelState build() => const NowPlayingPanelState();

  /// [animate] false jumps straight to fully open (restoring a state).
  void open({bool animate = true}) =>
      state = state.copyWith(open: true, queue: false, instant: !animate);

  /// [open] for a song that was just started: the player publishes it a moment
  /// after the start, and without a song the panel would close again.
  void openForStarted() {
    _awaited?.close();
    _awaited = null;
    if (ref.read(hasCurrentTrackProvider)) {
      open();
      return;
    }
    _awaited = ref.listen(hasCurrentTrackProvider, (_, has) {
      if (!has) return;
      _awaited?.close();
      _awaited = null;
      open();
    });
  }

  void openQueue() => state = state.copyWith(open: true, queue: true);

  /// Closes the panel; it no longer covers anything.
  void close() =>
      state = state.copyWith(open: false, covered: false, queue: false);
  void closeQueue() => state = state.copyWith(queue: false);

  void setCovered(bool covered) {
    if (state.covered == covered) return;
    state = state.copyWith(covered: covered);
  }
}

final nowPlayingPanelProvider =
    NotifierProvider<NowPlayingPanel, NowPlayingPanelState>(
      NowPlayingPanel.new,
    );
