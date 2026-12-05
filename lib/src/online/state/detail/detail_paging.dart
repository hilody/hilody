import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/paging/card_page_merge.dart';
import '../browse/tab_results.dart' show pagingFailure;
import '../search/rate_limit_window.dart';
import '../search/online_search_state.dart' show PagingIdle;
import 'detail_state.dart';

/// Sections of a detail answer worth showing, in the plugin's order: no
/// empty section, no lazy one (no plugin sends them), and none whose cards
/// are all among [rows] (a list that only repeats the tracks).
List<PageSection> shownSections(
  List<PageSection> sections,
  List<OnlineCard> rows,
) {
  final rowIds = {for (final c in rows) (c.kind, c.id)};
  return [
    for (final s in sections)
      if (s.lazy == null &&
          s.cards.isNotEmpty &&
          !s.cards.every((c) => rowIds.contains((c.kind, c.id))))
        s,
  ];
}

/// What the first answer turned into; null = abandoned.
DetailState? detailAfterFirst(OnlineResult<DetailRead> result, DateTime now) {
  switch (result) {
    case OnlineAbandoned():
      return null;
    case OnlineFailed(:final failure):
      final at = retryAtOf(failure, now);
      return DetailFailed(failure, at, rateSpanOf(at, now));
    case OnlineOk(:final value):
      final detail = value.detail;
      final header = detail.header;
      if (header == null) {
        // A first page always has a head; an answer without one is broken.
        return const DetailFailed(
          OnlineFailure(OnlineFailureKind.invalidOutput),
        );
      }
      final first = firstCardPage(detail.tracks, detail.next);
      return DetailLoaded(
        header: header,
        rows: first.cards,
        sections: shownSections(detail.sections, first.cards),
        next: first.next,
        capped: first.capped,
        pages: first.pages,
        seenNext: first.seenNext,
      );
  }
}

/// A later page added to [loaded]; null = abandoned.
DetailLoaded? detailAfterNext(
  DetailLoaded loaded,
  OnlineResult<DetailRead> result,
  DateTime now,
) => switch (result) {
  OnlineAbandoned() => null,
  OnlineFailed(:final failure) => loaded.copyWith(
    paging: pagingFailure(failure, now),
  ),
  OnlineOk(:final value) => _merged(loaded, value.detail),
};

DetailLoaded _merged(DetailLoaded loaded, OnlineDetail page) {
  final m = mergeCardPage(
    loaded: loaded.rows,
    seenNext: loaded.seenNext,
    pages: loaded.pages,
    page: page.tracks,
    pageNext: page.next,
  );
  return loaded.copyWith(
    rows: m.cards,
    next: m.next,
    clearNext: m.next == null,
    capped: loaded.capped || m.capped,
    pages: m.pages,
    seenNext: m.seenNext,
    paging: const PagingIdle(),
  );
}
