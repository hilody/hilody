part of 'player_controller.dart';

/// The pause for a volume of 0 and the way back. Runs inside the chain.
extension _Silence on PlayerController {
  Future<void> _pauseForSilenceBody({required bool hold}) async {
    if (_intent != PlayIntent.playing) return;
    overrulePendingPlays();
    // Like any command that pauses, it ends a running sleep fade; a call that
    // finds nothing to do leaves the fade alone.
    _endFadeDeferred();
    final entryId = _queue.currentItem?.entryId;
    // The pause clears a hold, so the new one is set after it.
    await _pauseBody(immediate: true);
    if (hold && entryId != null) {
      _silenceHold = (entryId: entryId, atMs: nowMs);
    }
    _notice(const PausedForSilence());
  }

  Future<void> _resumeFromSilenceBody(Duration? limit) async {
    final held = _silenceHold;
    if (held == null) return;
    if (_intent != PlayIntent.paused ||
        held.entryId != _queue.currentItem?.entryId) {
      _silenceHold = null;
      return;
    }
    // A clock set back counts as no time passed.
    final elapsed = max(0, nowMs - held.atMs);
    if (limit != null && elapsed > limit.inMilliseconds) {
      _silenceHold = null;
      return;
    }
    _endFadeDeferred();
    _startPlaying(asked: false);
  }

  /// Drops a hold that no longer fits the state: the intent left paused, or
  /// the entry changed or ran out. Runs before every publish so a listener
  /// never sees a stale hold.
  void _checkSilenceHold() {
    final held = _silenceHold;
    if (held == null) return;
    if (_intent != PlayIntent.paused ||
        _stoppedOrEnded ||
        held.entryId != _queue.currentItem?.entryId) {
      _silenceHold = null;
    }
  }
}
