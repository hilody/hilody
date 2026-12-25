/// Records listens that did not go through this app's player (an extension
/// that plays the library on another device). Same rule and history switch as
/// the player's own listens.
abstract interface class OutsideListens {
  /// False when it does not count: history is off, the rule is not met, the
  /// track is unknown, the history of [startedAt] was cleared, or [startedAt]
  /// is in the future or older than [outsideListenMaxAge]. Throws when the
  /// write fails or the app is closing.
  Future<bool> record({
    required int trackId,
    required DateTime startedAt,
    required Duration listened,
  });
}

/// The oldest listen that can still arrive, and so how long a cleared range
/// has to be remembered to keep its plays from coming back.
const outsideListenMaxAge = Duration(days: 7);
