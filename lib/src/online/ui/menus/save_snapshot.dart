import '../../domain/contract/online_card.dart';
import '../../domain/paging/card_page_merge.dart';
import '../../state/detail/detail_key.dart';

/// What a save starts from: the cards an album or artist page holds and the
/// page it has to follow, as they were when the user asked.
class SaveSnapshot {
  const SaveSnapshot({
    required this.key,
    required this.title,
    required this.sourceName,
    required this.cards,
    this.next,
    this.seenNext = const {},
    this.pages = 1,
    this.total,
    this.tail = const [],
  });

  final DetailKey key;

  /// The page's name: the playlist's name unless it cleans to nothing.
  final String title;
  final String sourceName;

  /// Track cards only, in screen order.
  final List<OnlineCard> cards;

  /// Token of the next page of the tracks; null = nothing more to follow.
  final String? next;
  final Set<String> seenNext;
  final int pages;

  /// Songs the page says it has; null when it does not say.
  final int? total;

  /// Track cards that come after every paged row (an artist's list
  /// sections), as the screen and the play button order them. They are
  /// appended once paging is done, skipping ids already held.
  final List<OnlineCard> tail;
}

/// [cards] then the [tail] cards whose id is not among them, cut to the
/// paging cap.
List<OnlineCard> saveCardsWithTail(
  List<OnlineCard> cards,
  List<OnlineCard> tail,
) => _withTail(cards, tail).take(maxPagedRows).toList();

/// True when [cards] and the [tail] cards hold more than the paging cap, so
/// [saveCardsWithTail] cuts songs off.
bool saveCardsExceedCap(List<OnlineCard> cards, List<OnlineCard> tail) =>
    _withTail(cards, tail).length > maxPagedRows;

List<OnlineCard> _withTail(List<OnlineCard> cards, List<OnlineCard> tail) {
  final seen = {for (final c in cards) c.id};
  return [
    ...cards,
    for (final c in tail)
      if (seen.add(c.id)) c,
  ];
}
