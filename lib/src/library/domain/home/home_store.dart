import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../browse/browse_items.dart';

/// What the Home shelves and see-all pages read. Songs come back as ids in
/// shelf order, albums and artists as encoded keys in shelf order; the
/// `*Infos` / `*Summaries` reads turn a page of them into rows and keep the
/// caller's order, dropping what no longer exists.
///
/// Two predicates (see `docs/system-architecture-library.md`, Home reads):
/// the **library** one (a visible song, local or an online song in the
/// Library) for Mới thêm and [hasTracks]; the album and artist reads count
/// local songs only; the **played** one (library or a `remote` row) for
/// Nghe gần đây and Kí ức. The plugin state is never a part of a
/// query: a locked or removed plugin's song stays.
abstract interface class HomeStore {
  /// Songs by their newest counted play, newest first; at most [limit].
  Future<List<TrackId>> recentTrackIds(int limit);

  /// Songs played in `[start, end)`, most plays first; at most [limit].
  Future<List<TrackId>> memoryTrackIds(int start, int end, int limit);

  /// Library songs with `added_at` in `[since, until)` (null = no bound),
  /// newest first; at most [limit].
  Future<List<TrackId>> addedTrackIds({
    int? since,
    int? until,
    required int limit,
  });

  /// Oldest and newest `added_at` of the library songs; null with none.
  Future<({int first, int last})?> addedBounds();

  /// Local days of `[start, end)` that have a library song added.
  Future<Set<DateTime>> addedDays(int start, int end);

  /// `added_at` of the newest library song; null with none.
  Future<int?> newestAddedAt();

  /// Whether the library holds any song.
  Future<bool> hasTracks();

  /// Library album keys (encoded) by their newest play, at most [limit].
  Future<List<String>> recentAlbumKeys(int limit);

  /// Library artist keys (encoded) by their newest play, at most [limit].
  Future<List<String>> recentArtistKeys(int limit);

  Future<List<TrackInfo>> trackInfos(List<TrackId> ids);
  Future<List<AlbumSummary>> albumSummaries(List<String> keys);

  /// Artist cards: key, name, song count and photo (equal to the Artists
  /// page); album count and duration are 0, a card does not show them.
  Future<List<ArtistSummary>> artistSummaries(List<String> keys);

  /// Folded changes of the play log (inserts and deletes only).
  Stream<void> watchPlays();

  /// Raw changes of `tracks`; the throttle lives in state.
  Stream<void> watchTracks();
}
