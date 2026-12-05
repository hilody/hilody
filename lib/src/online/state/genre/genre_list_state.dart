import '../../domain/contract/genre_list.dart';
import '../../domain/failure/online_failure.dart';

/// What the Thể loại page shows.
sealed class GenreListState {
  const GenreListState();
}

/// Waiting for the scripts, the settings or the answer.
final class GenreListLoading extends GenreListState {
  const GenreListLoading();
}

/// A required setting is empty: nothing ran.
final class GenreListNeedsConfig extends GenreListState {
  const GenreListNeedsConfig(this.fieldTitles);

  final List<String> fieldTitles;
}

/// The list failed. [retryAt] and [span] are fixed when the failure arrived
/// (see `retryAtOf`, `rateSpanOf`); null = no known end.
final class GenreListFailed extends GenreListState {
  const GenreListFailed(this.failure, [this.retryAt, this.span]);

  final OnlineFailure failure;
  final DateTime? retryAt;
  final Duration? span;
}

final class GenreListLoaded extends GenreListState {
  const GenreListLoaded(this.list);

  final GenreList list;
}
