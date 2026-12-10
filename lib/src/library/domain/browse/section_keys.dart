import 'code_point_compare.dart';
import 'list_sections.dart';
import 'list_sort.dart';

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

/// Group of a name, from the exact string its list compares by: empty or
/// outside `a`-`z` is `#` ([SectionKey.other]), else its upper-case first
/// letter. Case and accents are already folded in that string.
SectionKey letterSectionOf(String folded) => sectionRankOf(folded) == 0
    ? SectionKey.other
    : SectionKey.letter(String.fromCharCode(folded.codeUnitAt(0) - 0x20));

/// Local year and month of a moment in milliseconds since the epoch.
typedef LocalMonth = ({int year, int month}) Function(int ms);

/// [LocalMonth] in the device's time zone.
({int year, int month}) deviceMonth(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return (year: d.year, month: d.month);
}

/// Width of the `added_at` blocks a song query groups by. Every real time
/// zone is a multiple of 15 minutes off UTC, so a block never straddles two
/// local months.
const addedAtBlockMs = 900000;

/// Band index of [n] against descending lower edges [mins]: the first edge
/// it reaches, else `mins.length` (the catch-all).
int _bandIndex(List<int> mins, int n) {
  for (var i = 0; i < mins.length; i++) {
    if (n >= mins[i]) return i;
  }
  return mins.length;
}

SectionKey yearSectionOf(int? year) =>
    year == null ? SectionKey.missing : SectionKey.year(year);

/// Group of a moment [ms] (null: none), by the local month.
SectionKey monthSectionOf(int? ms, {LocalMonth localMonthOf = deviceMonth}) {
  if (ms == null) return SectionKey.missing;
  final m = localMonthOf(ms);
  return SectionKey.month(m.year, m.month);
}

SectionKey durationSectionOf(int? durationMs) {
  if (durationMs == null) return SectionKey.missing;
  final minutes = durationMs ~/ 60000;
  for (var i = 0; i < durationBandMinutes.length; i++) {
    if (minutes < durationBandMinutes[i]) {
      return SectionKey.duration(DurationBand.values[i]);
    }
  }
  return SectionKey.duration(DurationBand.values.last);
}

SectionKey playsSectionOf(int plays) =>
    SectionKey.plays(PlayBand.values[_bandIndex(playBandMins, plays)]);

/// Songs per artist, folder, genre.
SectionKey songCountSectionOf(int songs) =>
    SectionKey.count(CountBand.values[_bandIndex(songCountBandMins, songs)]);

/// Albums per artist.
SectionKey albumCountSectionOf(int albums) => SectionKey.count(
  CountBand.values[5 + _bandIndex(albumCountBandMins, albums)],
);

SectionKey discSectionOf(int? disc) =>
    disc == null ? SectionKey.missing : SectionKey.disc(disc);

/// Group of one row of the song query `GROUP BY` of [criterion]: [raw] is
/// the bucket value the SQL grouped by (first character of the sort text,
/// the year, minutes, `added_at ~/ addedAtBlockMs`, the play count, the
/// disc). NULL is `?`. `added_at` is milliseconds since the epoch and never
/// negative, so its integer division by [addedAtBlockMs] floors.
SectionKey keyOfBucket(
  SortCriterion criterion,
  Object? raw, {
  LocalMonth localMonthOf = deviceMonth,
}) {
  if (raw == null) return SectionKey.missing;
  return switch (criterion) {
    SortCriterion.title ||
    SortCriterion.artist ||
    SortCriterion.album => letterSectionOf(raw as String),
    SortCriterion.year => yearSectionOf(raw as int),
    SortCriterion.dateAdded => monthSectionOf(
      (raw as int) * addedAtBlockMs,
      localMonthOf: localMonthOf,
    ),
    SortCriterion.playCount => playsSectionOf(raw as int),
    SortCriterion.duration => durationSectionOf((raw as int) * 60000),
    SortCriterion.trackNumber => discSectionOf(raw as int),
    SortCriterion.trackCount ||
    SortCriterion.albumCount ||
    SortCriterion.name ||
    SortCriterion.dateModified ||
    SortCriterion.playlistOrder => throw ArgumentError.value(
      criterion,
      'criterion',
      'not a song criterion: no section key',
    ),
  };
}
