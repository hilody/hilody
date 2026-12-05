import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import '../search/online_search_state.dart' show PagingIdle, PagingState;

/// What an album, playlist or artist page shows.
sealed class DetailState {
  const DetailState();
}

/// Waiting for the scripts, the settings or the first answer.
final class DetailLoading extends DetailState {
  const DetailLoading();
}

/// A required setting is empty: nothing ran.
final class DetailNeedsConfig extends DetailState {
  const DetailNeedsConfig(this.fieldTitles);

  final List<String> fieldTitles;
}

/// The first page failed. [retryAt] and [span] are fixed when the failure
/// arrived (see `retryAtOf`, `rateSpanOf`); null = no known end.
final class DetailFailed extends DetailState {
  const DetailFailed(this.failure, [this.retryAt, this.span]);

  final OnlineFailure failure;
  final DateTime? retryAt;
  final Duration? span;
}

/// The first page was read.
final class DetailLoaded extends DetailState {
  const DetailLoaded({
    required this.header,
    required this.rows,
    required this.sections,
    this.next,
    this.paging = const PagingIdle(),
    this.capped = false,
    this.pages = 1,
    this.seenNext = const {},
  });

  final DetailHeader header;

  /// The loaded `tracks` of the answer, repeats dropped.
  final List<OnlineCard> rows;

  /// Sections of the first answer in the plugin's order: no empty or lazy
  /// section, none that only repeats [rows].
  final List<PageSection> sections;

  /// Token of the next page of [rows]; null = nothing more to load.
  final String? next;
  final PagingState paging;

  /// Paging stopped short of the plugin's end (a cap, a repeated token, a
  /// page with nothing new).
  final bool capped;
  final int pages;
  final Set<String> seenNext;

  DetailLoaded copyWith({
    List<OnlineCard>? rows,
    String? next,
    bool clearNext = false,
    PagingState? paging,
    bool? capped,
    int? pages,
    Set<String>? seenNext,
  }) => DetailLoaded(
    header: header,
    rows: rows ?? this.rows,
    sections: sections,
    next: clearNext ? null : next ?? this.next,
    paging: paging ?? this.paging,
    capped: capped ?? this.capped,
    pages: pages ?? this.pages,
    seenNext: seenNext ?? this.seenNext,
  );
}
