import '../../media/domain/track_id.dart';

/// Keeps the length the engine measured for a remote track whose row has none.
abstract interface class RemoteDurationStore {
  /// Stores [durationMs] for [id] when the row is a remote track without a
  /// duration. Never overwrites a known value; ignores unusable lengths.
  Future<void> storeIfMissing(TrackId id, int durationMs);
}

/// Stores nothing (a bare container, tests that do not care).
class NoRemoteDurationStore implements RemoteDurationStore {
  const NoRemoteDurationStore();

  @override
  Future<void> storeIfMissing(TrackId id, int durationMs) async {}
}
