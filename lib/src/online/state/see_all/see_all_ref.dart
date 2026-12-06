import '../../data/contract/card_reader.dart' show idProblem;
import '../../domain/contract/contract_limits.dart';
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

/// A section of an artist page; [id] is the plugin's artist id.
final class ArtistSeeAll extends SeeAllRef {
  const ArtistSeeAll(this.id, super.section);

  final String id;

  @override
  Map<String, String> toQuery() => {
    'from': 'artist',
    'id': id,
    's': '$section',
  };

  @override
  bool operator ==(Object other) =>
      other is ArtistSeeAll && other.id == id && other.section == section;

  @override
  int get hashCode => Object.hash(ArtistSeeAll, id, section);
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
    case 'artist':
      final id = query['id'];
      return id == null || idProblem(id) != null
          ? null
          : ArtistSeeAll(id, section);
    case 'genre':
      final input = query['in'];
      return validGenreInput(input) ? GenreSeeAll(input!, section) : null;
  }
  return null;
}

/// An index below the contract's section / tab cap, written in plain digits.
int? _index(String? raw) {
  if (raw == null || !RegExp(r'^\d{1,2}$').hasMatch(raw)) return null;
  final n = int.parse(raw);
  return n < maxSections ? n : null;
}
