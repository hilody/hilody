import '../../domain/failure/online_failure.dart';
import '../browse/tab_state.dart';

/// What the page of one genre shows.
sealed class GenrePageState {
  const GenrePageState();
}

/// Waiting for the scripts, the settings or the first answer.
final class GenrePageLoading extends GenrePageState {
  const GenrePageLoading();
}

/// A required setting is empty: nothing ran.
final class GenrePageNeedsConfig extends GenrePageState {
  const GenrePageNeedsConfig(this.fieldTitles);

  final List<String> fieldTitles;
}

/// The first page failed. [retryAt] and [span] are fixed when it arrived.
final class GenrePageFailed extends GenrePageState {
  const GenrePageFailed(this.failure, [this.retryAt, this.span]);

  final OnlineFailure failure;
  final DateTime? retryAt;
  final Duration? span;
}

/// The first page was read: [tab] is a flat list (one `list` answer, paged)
/// or sections (not paged), see `genreTabFromPage`.
final class GenrePageLoaded extends GenrePageState {
  const GenrePageLoaded(this.tab);

  final TabLoaded tab;
}
