import 'track_hit.dart';

/// Resolves raw track ids to what the user can see. Every tool, chip and
/// variable that takes a track id goes through this first.
abstract interface class TrackLookup {
  /// Splits [ids] into the visible tracks and the absent ids. Absent means
  /// missing, hidden, an online song outside the Library, hidden as a
  /// duplicate, or not in the database.
  ///
  /// `visible` keeps the order of [ids] and holds each track once (a repeated
  /// id is reported once, at its first position). `absent` keeps input order
  /// and each id once.
  Future<({List<TrackHit> visible, List<int> absent})> visibleOf(List<int> ids);

  /// Like [visibleOf], for songs a play queue may take: on-disk and online
  /// songs, never a missing, hidden or duplicate-hidden one.
  Future<({List<TrackHit> visible, List<int> absent})> playableOf(
    List<int> ids,
  );

  /// Like [visibleOf], for songs a playlist or Favorites may save: Library
  /// songs (`lib = 1`) and non-duplicate-hidden online songs; excluded local
  /// files, missing, hidden and duplicate-hidden rows stay absent.
  /// `newToLibrary` counts the returned online songs not yet in the Library.
  Future<({List<TrackHit> visible, List<int> absent, int newToLibrary})>
  savableOf(List<int> ids);
}
