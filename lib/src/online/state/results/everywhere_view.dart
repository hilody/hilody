import '../../../media/domain/track_id.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/results/result_kind.dart';
import '../../domain/results/search_hit.dart';
import '../../domain/results/search_place.dart';

/// Song rows of "Tất cả". A chip starts with at most this many of the rows
/// "Tất cả" showed of its kind, so a long library shelf does not push every
/// other place to the end.
const everywhereSongRows = 6;

/// Where one place stands for the list on screen.
enum PlaceState {
  /// Being asked, or waiting for its turn.
  running,
  done,

  /// It answered and has nothing.
  empty,
  failed,
}

class PlaceStatus {
  const PlaceStatus(
    this.place,
    this.state, {
    this.failure,
    this.retryAt,
    this.span,
    this.pageFailure,
    this.retrying = false,
    this.nothingYet = false,
  });

  final SearchPlace place;
  final PlaceState state;

  /// Why [state] is failed; null for the library.
  final OnlineFailure? failure;

  /// A retry before this does nothing.
  final DateTime? retryAt;

  /// Length of the pause when it began, to draw the wait.
  final Duration? span;

  /// A later run of this place failed, a next page or the chip's filter: the
  /// rows it has stay.
  final OnlineFailure? pageFailure;

  /// A failed source being asked again; [failure] is still the old one.
  final bool retrying;

  /// It has nothing and only its next page is being asked.
  final bool nothingYet;
}

/// What the search of every place shows for one chip.
class EverywhereView {
  const EverywhereView({
    this.kind,
    this.parts = const {},
    this.places = const [],
    this.kinds = const {},
    this.canLoadMore = false,
    this.byScroll = false,
    this.librarySongCount = 0,
    this.played = const {},
    this.locked = false,
    this.sorts = 0,
  });

  /// The chosen chip; null = "Tất cả".
  final ResultKind? kind;

  /// Rows of each kind, a null row being a grey one. "Tất cả" has every kind
  /// (a list may be empty) with at most [everywhereSongRows] songs, a chip
  /// only its own, whole (the library gives at most 200 of a kind).
  final Map<ResultKind, List<SearchHit?>> parts;

  /// The library first, then the sources, then the cloud accounts, each in
  /// their order.
  final List<PlaceStatus> places;

  /// The kinds some place has or may still have: the other chips are dimmed.
  final Set<ResultKind> kinds;

  /// A chip has places with a next page and nothing is being waited for.
  final bool canLoadMore;

  /// Some of those pages only come when the user scrolls.
  final bool byScroll;

  /// Every source answered "Tất cả" or its wait is over: what failed or
  /// found nothing may be said.
  final bool locked;

  /// Counts the new orders of a query sent again: the list goes to its top.
  final int sorts;

  /// Library songs that match, listed or not.
  final int librarySongCount;

  /// Track ids of the source rows last played from here.
  final Map<HitKey, TrackId> played;

  /// The library track behind [hit], for the "playing" mark; null when the
  /// row has not been played.
  TrackId? trackOf(SearchHit hit) =>
      hit is LibrarySongHit ? hit.id : played[hit.key];
}
