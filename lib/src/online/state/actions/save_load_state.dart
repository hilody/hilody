import '../../domain/contract/online_card.dart';
import '../../domain/failure/online_failure.dart';

/// Where a paged save stands.
sealed class SaveLoad {
  const SaveLoad();
}

/// Pages are being read; [count] cards are held.
final class SaveLoading extends SaveLoad {
  const SaveLoading(this.count);

  final int count;
}

/// Every page is read (or paging stopped): [cards] are the track cards to
/// save, at most [maxPagedRows].
final class SaveDone extends SaveLoad {
  const SaveDone(
    this.cards, {
    this.truncated = false,
    this.stoppedEarly = false,
  });

  final List<OnlineCard> cards;

  /// More cards were loaded than [cards] holds (cut at [maxPagedRows]).
  final bool truncated;

  /// Paging stopped while the source still offered a next page (a cap, a
  /// repeated token, the page limit, or an empty page).
  final bool stoppedEarly;
}

/// A page failed, or the plugin went away ([OnlineFailureKind.pluginMissing]).
/// Nothing is written; [count] cards were held.
final class SaveFailed extends SaveLoad {
  const SaveFailed(this.failure, this.count);

  final OnlineFailure failure;
  final int count;
}

/// The user gave up.
final class SaveCancelled extends SaveLoad {
  const SaveCancelled();
}
