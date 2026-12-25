import '../../../media/domain/track_id.dart';

/// Above this many matching songs, the result is not ranked by bm25.
const int librarySearchRankLimit = 5000;

/// The search screen's reads over the whole library. Every word of a query
/// must begin a word of a searched field (accents, case and `đ` folded);
/// only songs the Library shows count. The query is cut like `TrackSearch`.
abstract interface class LibrarySearch {
  /// All matching songs, in display order. [stillWanted] is asked between
  /// statements; once false the read stops and returns null.
  Future<List<TrackId>?> songs(String query, {bool Function()? stillWanted});
}
