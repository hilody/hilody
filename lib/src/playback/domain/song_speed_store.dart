import '../../media/domain/track_id.dart';

/// The playback speed the user set for single songs. A song without an entry
/// plays at the global speed.
abstract interface class SongSpeedStore {
  /// Every stored speed, one entry per song the user set by hand (tens to
  /// hundreds), so the caller can keep them in memory.
  ///
  /// A database error is not caught: it reaches the caller, which treats a
  /// failed read as empty and logs it.
  Future<Map<TrackId, double>> loadAll();

  /// Stores [speed] for [id], moved to the playback grid and clamped to its
  /// range. 1.0 is a valid own speed. Returns false, writing nothing, for a
  /// value that is not finite, an unknown track or a failed write; never
  /// throws.
  Future<bool> set(TrackId id, double speed);

  /// Removes the speed of [id]; true also when there was none. Returns false
  /// when the write failed; never throws.
  Future<bool> clear(TrackId id);
}

/// Stores nothing (a bare container, tests that do not care): reads empty,
/// writes report false because nothing was kept.
class NoSongSpeedStore implements SongSpeedStore {
  const NoSongSpeedStore();

  @override
  Future<Map<TrackId, double>> loadAll() async => const {};

  @override
  Future<bool> set(TrackId id, double speed) async => false;

  @override
  Future<bool> clear(TrackId id) async => false;
}
