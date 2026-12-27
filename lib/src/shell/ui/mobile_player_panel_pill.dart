import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../playback/domain/small_player.dart';
import '../../playback/state/small_player_providers.dart';
import '../../playback/ui/bubble_preview.dart';
import '../../playback/ui/flight_source.dart';
import '../../playback/ui/small_player_swap_state.dart';
import '../state/now_playing_cover_away.dart';

/// The floating pill as the collapsed form of the player panel.
class PanelPill {
  PanelPill(this._ref) : _coverAway = _ref.read(nowPlayingCoverAwayProvider);

  final WidgetRef _ref;
  final ValueNotifier<bool> _coverAway;
  bool _away = false;

  /// Whether the small player is the pill now.
  bool get chosen => _ref.read(smallPlayerProvider) == SmallPlayer.bubble;

  FlightSource get flight => _ref.read(pillFlightProvider);

  /// The pill as laid out, in the coordinates of [panel]; null while the card
  /// is chosen or there is no pill to measure.
  Rect? rectIn(RenderObject? panel) {
    if (!chosen || panel is! RenderBox || !panel.attached) return null;
    try {
      final frame = _ref
          .read(smallPlayerSwapProvider.notifier)
          .rectsOf(SmallPlayer.bubble)
          ?.frame;
      if (frame == null) return null;
      return panel.globalToLocal(frame.topLeft) & frame.size;
    } on Object {
      // The pill is leaving the tree in this frame (the song ended).
      return null;
    }
  }

  /// Brings a tucked pill out at once; true when it has moved, and can only be
  /// measured after the next frame.
  bool wake() {
    if (!chosen) return false;
    final pill = _ref.read(bubblePillProvider);
    if (!pill.tucked) return false;
    pill.wake(animate: false);
    return !pill.tucked;
  }

  /// Unseen or back, in the same frame unless the tree is building. Writes only
  /// on a change: the Now Playing page of its own uses the same flag.
  void setAway(bool away) {
    if (away == _away) return;
    _away = away;
    _outsideBuild(() => _coverAway.value = _away);
    ready();
  }

  /// Puts the unseen pill where it shows next, out in full: the panel closes
  /// onto it, and it may have tucked under a page over the panel.
  void ready() => _outsideBuild(() {
    if (_away) _ref.read(bubblePillProvider).wake(animate: false);
  });

  static void _outsideBuild(VoidCallback run) {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => run());
    } else {
      run();
    }
  }
}
