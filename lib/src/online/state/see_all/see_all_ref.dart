import '../../data/contract/card_reader.dart' show idProblem;
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/online_card.dart' show OnlineCardKind;
import '../genre/genre_key.dart' show validGenreInput;

/// Which section a Xem tất cả page lists, and which page owns that section.
/// Value equality: it is part of a provider family key and the route query
/// round-trips through [toQuery] / [seeAllRefOf].
sealed class SeeAllRef {
  const SeeAllRef(this.section);

  /// Index of the section in its owner's section list.
  final int section;

  /// The query of the route; read back by [seeAllRefOf].
  Map<String, String> toQuery();
}

/// A section of a source page tab (a lazy one once loaded).
final class TabSeeAll extends SeeAllRef {
  const TabSeeAll(this.tab, super.section);

  final int tab;

  @override
  Map<String, String> toQuery() => {
    'from': 'tab',
    'tab': '$tab',
    's': '$section',
  };

  @override
  bool operator ==(Object other) =>
      other is TabSeeAll && other.tab == tab && other.section == section;

  @override
  int get hashCode => Object.hash(TabSeeAll, tab, section);
}

/// A section of a detail page (album, playlist or artist); [id] is the
/// plugin's id of that page's item.
final class DetailSeeAll extends SeeAllRef {
  const DetailSeeAll(this.kind, this.id, super.section);

  final OnlineCardKind kind;
  final String id;

  @override
  Map<String, String> toQuery() => {
    'from': kind.name,
    'id': id,
    's': '$section',
  };

  @override
  bool operator ==(Object other) =>
      other is DetailSeeAll &&
      other.kind == kind &&
      other.id == id &&
      other.section == section;

  @override
  int get hashCode => Object.hash(DetailSeeAll, kind, id, section);
}

/// A section of the page of one genre (a sections answer); [input] is the
/// genre's own input.
final class GenreSeeAll extends SeeAllRef {
  const GenreSeeAll(this.input, super.section);

  final String input;

  @override
  Map<String, String> toQuery() => {
    'from': 'genre',
    'in': input,
    's': '$section',
  };

  @override
  bool operator ==(Object other) =>
      other is GenreSeeAll && other.input == input && other.section == section;

  @override
  int get hashCode => Object.hash(GenreSeeAll, input, section);
}

/// A section of the unfiltered results of one search; [query] is the search
/// text and [section] indexes the sections as the results page shows them.
final class SearchSeeAll extends SeeAllRef {
  const SearchSeeAll(this.query, super.section);

  final String query;

  @override
  Map<String, String> toQuery() => {
    'from': 'search',
    'q': query,
    's': '$section',
  };

  @override
  bool operator ==(Object other) =>
      other is SearchSeeAll && other.query == query && other.section == section;

  @override
  int get hashCode => Object.hash(SearchSeeAll, query, section);
}

/// The ref a route query names, or null when it names none this build can
/// open (missing, unknown `from`, out-of-range index, an id or genre input the
/// plugin contract refuses).
SeeAllRef? seeAllRefOf(Map<String, String> query) {
  final section = _index(query['s']);
  if (section == null) return null;
  switch (query['from']) {
    case 'tab':
      final tab = _index(query['tab']);
      return tab == null ? null : TabSeeAll(tab, section);
    case 'album' || 'playlist' || 'artist':
      final id = query['id'];
      if (id == null || idProblem(id) != null) return null;
      final kind = switch (query['from']) {
        'album' => OnlineCardKind.album,
        'playlist' => OnlineCardKind.playlist,
        _ => OnlineCardKind.artist,
      };
      return DetailSeeAll(kind, id, section);
    case 'genre':
      final input = query['in'];
      return validGenreInput(input) ? GenreSeeAll(input!, section) : null;
    case 'search':
      final q = query['q'];
      // The same bound the search routes apply.
      if (q == null || q.trim().isEmpty || q.runes.length > maxQueryRunes) {
        return null;
      }
      return SearchSeeAll(q, section);
  }
  return null;
}

/// An index below the contract's section / tab cap, written in plain digits.
int? _index(String? raw) {
  if (raw == null || !RegExp(r'^\d{1,2}$').hasMatch(raw)) return null;
  final n = int.parse(raw);
  return n < maxSections ? n : null;
}
