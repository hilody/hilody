/// Duration groups of a song list, by whole minutes (`<3`, `3-4`, `4-5`,
/// `5+`).
enum DurationBand { under3, from3, from4, from5 }

/// Play-count groups (`100+`, `50-99`, `10-49`, `1-9`, `0`).
enum PlayBand { from100, from50, from10, from1, none }

/// Count groups. Songs per artist / folder: `100+`, `50-99`, `10-49`, `2-9`,
/// `1`. Albums per artist: `10+`, `5-9`, `2-4`, `1`, `0`.
enum CountBand {
  songs100,
  songs50,
  songs10,
  songs2,
  songs1,
  albums10,
  albums5,
  albums2,
  albums1,
  albums0,
}

/// Lower edges of the bands, one place to change them. Descending lists are
/// read "first edge the value reaches"; the band after the last edge is the
/// catch-all.
const durationBandMinutes = [3, 4, 5];
const playBandMins = [100, 50, 10, 1];
const songCountBandMins = [100, 50, 10, 2];
const albumCountBandMins = [10, 5, 2, 1];

/// The group a row belongs to in a sorted list. A key is only a value:
/// the text shown for it (and its l10n) is the UI's business.
sealed class SectionKey {
  const SectionKey();

  /// First letter `A`-`Z` of a name.
  const factory SectionKey.letter(String letter) = LetterSection;

  /// Digits, symbols, other scripts, emoji (`#`).
  static const SectionKey other = OtherSection();

  /// No value (`?`).
  static const SectionKey missing = MissingSection();

  const factory SectionKey.year(int year) = YearSection;
  const factory SectionKey.month(int year, int month) = MonthSection;
  const factory SectionKey.duration(DurationBand band) = DurationSection;
  const factory SectionKey.plays(PlayBand band) = PlaysSection;
  const factory SectionKey.count(CountBand band) = CountSection;
  const factory SectionKey.disc(int disc) = DiscSection;

  Object get _value;

  @override
  bool operator ==(Object other) =>
      other is SectionKey &&
      other.runtimeType == runtimeType &&
      other._value == _value;

  @override
  int get hashCode => Object.hash(runtimeType, _value);

  @override
  String toString() => '$runtimeType($_value)';
}

final class LetterSection extends SectionKey {
  const LetterSection(this.letter);
  final String letter;
  @override
  Object get _value => letter;
}

final class OtherSection extends SectionKey {
  const OtherSection();
  @override
  Object get _value => 0;
}

final class MissingSection extends SectionKey {
  const MissingSection();
  @override
  Object get _value => 0;
}

final class YearSection extends SectionKey {
  const YearSection(this.year);
  final int year;
  @override
  Object get _value => year;
}

final class MonthSection extends SectionKey {
  const MonthSection(this.year, this.month);
  final int year;

  /// 1-12.
  final int month;
  @override
  Object get _value => (year, month);
}

final class DurationSection extends SectionKey {
  const DurationSection(this.band);
  final DurationBand band;
  @override
  Object get _value => band;
}

final class PlaysSection extends SectionKey {
  const PlaysSection(this.band);
  final PlayBand band;
  @override
  Object get _value => band;
}

final class CountSection extends SectionKey {
  const CountSection(this.band);
  final CountBand band;
  @override
  Object get _value => band;
}

final class DiscSection extends SectionKey {
  const DiscSection(this.disc);
  final int disc;
  @override
  Object get _value => disc;
}

/// [count] consecutive rows from [firstIndex] that share [key].
class SectionRun {
  const SectionRun(this.key, this.firstIndex, this.count);

  final SectionKey key;
  final int firstIndex;
  final int count;

  @override
  bool operator ==(Object other) =>
      other is SectionRun &&
      other.key == key &&
      other.firstIndex == firstIndex &&
      other.count == count;

  @override
  int get hashCode => Object.hash(key, firstIndex, count);

  @override
  String toString() => 'SectionRun($key, $firstIndex, $count)';
}

/// Where each group starts in a sorted list. Runs follow the row order and
/// tile `0..total`. A key that comes back after another one keeps a run of
/// its own for each stretch (the bubble stays right; a sheet merges them).
class ListSections {
  const ListSections(this.runs, this.total);

  /// A list with no groups (a hand-arranged order).
  static const none = ListSections([], 0);

  final List<SectionRun> runs;
  final int total;

  bool get isEmpty => runs.isEmpty;

  /// Runs from `(key, count)` pairs already in row order; neighbours with the
  /// same key become one run.
  factory ListSections.fromBuckets(
    Iterable<({SectionKey key, int count})> buckets,
  ) {
    final runs = <SectionRun>[];
    var at = 0;
    for (final b in buckets) {
      if (b.count <= 0) continue;
      final last = runs.isEmpty ? null : runs.last;
      if (last != null && last.key == b.key) {
        runs[runs.length - 1] = SectionRun(
          last.key,
          last.firstIndex,
          last.count + b.count,
        );
      } else {
        runs.add(SectionRun(b.key, at, b.count));
      }
      at += b.count;
    }
    return ListSections(List.unmodifiable(runs), at);
  }

  /// Runs of an in-memory list already sorted, one pass over [keyOf]. [keyOf]
  /// must read the same key the sort compared by.
  static ListSections ofItems<T>(
    List<T> sorted,
    SectionKey Function(T item) keyOf,
  ) => ListSections.fromBuckets(
    sorted.map((item) => (key: keyOf(item), count: 1)),
  );

  @override
  bool operator ==(Object other) =>
      other is ListSections &&
      other.total == total &&
      _sameRuns(other.runs, runs);

  @override
  int get hashCode => Object.hash(total, Object.hashAll(runs));

  @override
  String toString() => 'ListSections($total, $runs)';
}

bool _sameRuns(List<SectionRun> a, List<SectionRun> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
