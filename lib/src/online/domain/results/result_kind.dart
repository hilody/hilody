import '../contract/online_card.dart';
import '../contract/online_page.dart';

/// The kinds a results page groups its cards by, in the order of their chips.
enum ResultKind { songs, albums, artists, playlists }

ResultKind resultKindOf(OnlineCardKind kind) => switch (kind) {
  OnlineCardKind.track => ResultKind.songs,
  OnlineCardKind.album => ResultKind.albums,
  OnlineCardKind.artist => ResultKind.artists,
  OnlineCardKind.playlist => ResultKind.playlists,
};

/// The source's filter (its input) for each kind, read from an unfiltered
/// answer. A filter that declares its kind comes first. For the other kinds, a
/// section that names one of the undeclared filters and holds one kind of card
/// only says what that filter returns. Filter names are never guessed at. The
/// first filter of a kind wins; the others stay the source's own.
Map<ResultKind, String> kindFilters(OnlinePage page) {
  final found = <ResultKind, String>{};
  final declared = <String>{};
  for (final f in page.filters) {
    final kind = f.kind;
    if (kind == null) continue;
    declared.add(f.input);
    found.putIfAbsent(resultKindOf(kind), () => f.input);
  }
  final inputs = {for (final f in page.filters) f.input}.difference(declared);
  for (final s in page.sections) {
    final input = s.moreFilter;
    if (input == null || !inputs.contains(input) || s.cards.isEmpty) continue;
    final kind = resultKindOf(s.cards.first.kind);
    if (found.containsValue(input) ||
        s.cards.any((c) => resultKindOf(c.kind) != kind)) {
      continue;
    }
    found.putIfAbsent(kind, () => input);
  }
  return found;
}
