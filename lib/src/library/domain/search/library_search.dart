import 'package:collection/collection.dart';

import '../../../media/domain/track_id.dart';
import '../browse/browse_items.dart';

/// Above this many matching songs, the result is not ranked by bm25.
const int librarySearchRankLimit = 5000;

/// Cards on each shelf of the "all" view.
const int librarySearchShelfLimit = 20;

/// Cards when only albums or only artists are shown.
const int librarySearchCardLimit = 200;

/// Matching albums or artists: the first [librarySearchCardLimit] keys in
/// display order, and how many match.
class LibraryKeyMatches {
  const LibraryKeyMatches(this.keys, this.total);

  static const empty = LibraryKeyMatches([], 0);

  final List<String> keys;
  final int total;

  @override
  bool operator ==(Object other) =>
      other is LibraryKeyMatches &&
      total == other.total &&
      const ListEquality<String>().equals(keys, other.keys);

  @override
  int get hashCode => Object.hash(total, Object.hashAll(keys));
}

/// The search screen's reads over the whole library. Every word of a query
/// must begin a word of a searched field (accents, case and `đ` folded);
/// only songs the Library shows count. The query is cut like `TrackSearch`.
///
/// Japanese, Chinese and Korean write no spaces between words, so a query
/// with such a letter is matched anywhere inside a field instead.
abstract interface class LibrarySearch {
  /// All matching songs, in display order. [stillWanted] is asked between
  /// statements; once false the read stops and returns null.
  Future<List<TrackId>?> songs(String query, {bool Function()? stillWanted});

  /// Albums matching in title or album artist (an online album, which has no
  /// album artist tag: its first artist).
  Future<LibraryKeyMatches?> albums(
    String query, {
    bool Function()? stillWanted,
  });

  /// Artists whose own name holds every word.
  Future<LibraryKeyMatches?> artists(
    String query, {
    bool Function()? stillWanted,
  });

  /// The cards of [keys], in that order; a key that is gone is left out.
  Future<List<AlbumSummary>> albumCards(List<String> keys);
  Future<List<ArtistSummary>> artistCards(List<String> keys);
}
