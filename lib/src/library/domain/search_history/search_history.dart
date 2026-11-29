import '../../../foundation/text/text_fold.dart';

const maxSearchHistory = 20;

/// Longer queries are still searched, but never kept as a recent search.
const maxRecordedQueryRunes = 500;

/// Recent searches, newest first. Immutable. Pure Dart.
class SearchHistory {
  const SearchHistory([this.entries = const []]);

  final List<String> entries;

  /// Never throws: anything that is not a list of usable strings is dropped,
  /// so a damaged settings file cannot log the queries it holds.
  static SearchHistory decode(Object? json) {
    if (json is! List) return const SearchHistory();
    var h = const SearchHistory();
    // Stored newest first: record oldest first so the order holds.
    for (final item in json.reversed) {
      if (item is String) h = h.record(item);
    }
    return h;
  }

  List<String> encode() => List.unmodifiable(entries);

  /// What makes two entries "the same search": case and diacritics folded,
  /// runs of whitespace collapsed to one space.
  static String _key(String s) =>
      foldDiacritics(s.replaceAll(RegExp(r'\s+'), ' '));

  /// [raw] first; an entry equal by [_key] is replaced (the stored text is
  /// the user's latest spelling, trimmed). A blank or too long query returns this same instance.
  SearchHistory record(String raw) {
    final text = raw.trim();
    if (text.isEmpty || text.runes.length > maxRecordedQueryRunes) return this;
    final key = _key(text);
    return SearchHistory(
      _capped([
        text,
        for (final e in entries)
          if (_key(e) != key) e,
      ]),
    );
  }

  /// The history without [entry] and where it was (-1 when absent).
  (SearchHistory, int) remove(String entry) {
    final index = entries.indexOf(entry);
    if (index < 0) return (this, -1);
    return (SearchHistory([...entries]..removeAt(index)), index);
  }

  /// Puts [entry] back at [index] (undo of [remove]) unless an equal entry
  /// exists now.
  SearchHistory restore(String entry, int index) {
    final key = _key(entry);
    if (entries.any((e) => _key(e) == key)) return this;
    final at = index.clamp(0, entries.length);
    return SearchHistory(_capped([...entries]..insert(at, entry)));
  }

  SearchHistory clear() => const SearchHistory();

  static List<String> _capped(List<String> l) =>
      l.length > maxSearchHistory ? l.sublist(0, maxSearchHistory) : l;
}
