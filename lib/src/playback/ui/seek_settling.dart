import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/playback_views.dart';
import '../state/playback_providers.dart';
import '../state/playback_scrub_provider.dart';

/// A published position this close to the seek target means the seek
/// landed (the controller's own landed window).
const Duration seekLandedWindow = Duration(seconds: 1);

/// The state of a Now Playing seek control: a hold or drag is published as
/// [playbackScrubProvider], and the target of a seek stays there while it
/// settles. Feed [landed] the published position.
mixin SeekSettling<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  late final PlaybackScrubNotifier _scrub;

  /// The target this control wrote while its seek settles; null otherwise.
  PlaybackScrub? _settling;
  Timer? _settleTimer;

  @override
  void initState() {
    super.initState();
    _scrub = ref.read(playbackScrubProvider.notifier);
  }

  @override
  void dispose() {
    _settleTimer?.cancel();
    final settling = _settling;
    if (settling != null) {
      // Not while the tree is being torn down: after the frame.
      final scrub = _scrub;
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => scrub.clear(settling),
      );
    }
    super.dispose();
  }

  /// The time under the finger, null when the hold ends.
  void scrubbing(int? entryId, Duration? at) {
    _endSettle(clear: false);
    // A hold that ends because the control is torn down (its gesture
    // recognizer gives the pointer up while the tree unmounts) reports during
    // the frame, when a provider must not change: say it after the frame.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      final scrub = _scrub;
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => scrub.report(entryId, at),
      );
      return;
    }
    _scrub.report(entryId, at);
  }

  /// Seeks and keeps the target shown until the player is there.
  void seekTo(int? entryId, Duration to) {
    ref.read(playerControllerProvider).seek(to);
    _endSettle(clear: false);
    _settling = _scrub.report(entryId, to);
    if (_settling != null) {
      _settleTimer = Timer(ref.read(seekSettleTimeoutProvider), _endSettle);
    }
  }

  /// Ends the settle where [p] shows the seek arrived, or another entry.
  void landed(PlaybackPosition? p) {
    final settling = _settling;
    if (settling == null) return;
    if (p == null ||
        p.entryId != settling.entryId ||
        (p.position - settling.at).abs() <= seekLandedWindow) {
      _endSettle();
    }
  }

  void _endSettle({bool clear = true}) {
    _settleTimer?.cancel();
    _settleTimer = null;
    final settling = _settling;
    _settling = null;
    if (clear && settling != null) _scrub.clear(settling);
  }
}
