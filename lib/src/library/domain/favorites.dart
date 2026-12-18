import '../../media/domain/track_id.dart';

/// Marks tracks as favorite. Favorites is one playlist (`favorites`); an
/// unfavorite is a hard delete of the entry.
abstract interface class FavoritesController {
  /// Favorites or unfavorites all [tracks] in one transaction. Idempotent:
  /// an already favorite track keeps its place. Throws [ArgumentError] (and
  /// changes nothing) when a track does not exist and [favorite] is true.
  Future<void> setFavorite(List<TrackId> tracks, bool favorite);

  /// Removes [tracks] from Favorites in one transaction and returns the ids
  /// that actually had a live favorite entry removed (in input order).
  Future<List<TrackId>> removeFavorites(List<TrackId> tracks);

  Future<void> toggle(TrackId track);
}
