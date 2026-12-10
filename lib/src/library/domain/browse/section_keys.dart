import 'code_point_compare.dart';

/// The one rule for the `#` group of name lists: a name whose folded sort
/// form does not start with `a`-`z` (digits, symbols, kana, Hangul, emoji,
/// empty) ranks 0 and forms one block before the `a`-`z` names (rank 1) in
/// A to Z order, after them in Z to A order. Input is always the exact string
/// the list compares by (`title_sort`, `sortKeyOf(name)`, the folded text of
/// a `NaturalKey`); a later transliteration swaps that input, not this rule.
/// The SQL twin is `sectionRankSql`; a parity test keeps the two equal.
int sectionRankOf(String folded) {
  if (folded.isEmpty) return 0;
  final u = folded.codeUnitAt(0);
  return u >= 0x61 && u <= 0x7a ? 1 : 0;
}

/// Orders two sort forms by [sectionRankOf], then by code point (what SQLite
/// BINARY gives), so Dart-sorted lists match `ORDER BY rank, col`.
int compareSortForms(String a, String b) {
  final c = sectionRankOf(a).compareTo(sectionRankOf(b));
  return c != 0 ? c : compareCodePoints(a, b);
}
