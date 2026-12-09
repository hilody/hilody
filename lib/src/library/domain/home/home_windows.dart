// Pure time windows of the Home page. Every bound is an epoch-ms value built
// from local calendar dates (`DateTime(y, m, d)`), so a day is 23, 24 or 25
// hours on DST changes and the arithmetic never uses fixed 24 h steps.

/// Half-open range `[start, end)` in epoch ms around the same calendar day of
/// the previous year: three days before the anchor up to three days after it.
/// Feb 29 uses Feb 28 because the previous year has no Feb 29.
({int start, int end}) memoriesWindow(DateTime now) {
  final year = now.year - 1;
  final leapDay = now.month == DateTime.february && now.day == 29;
  final day = leapDay ? 28 : now.day;
  return (
    start: DateTime(year, now.month, day - 3).millisecondsSinceEpoch,
    end: DateTime(year, now.month, day + 4).millisecondsSinceEpoch,
  );
}

/// The "recently added" presets, smallest window first.
enum HomeAddedWindow {
  day1('1d', 1),
  day3('3d', 3),
  day7('7d', 7),
  day30('30d', 30),
  all('all', null);

  const HomeAddedWindow(this.slug, this.days);

  /// Stable text for the URL.
  final String slug;

  /// Calendar days back, null for [all].
  final int? days;

  /// The window with [slug]; null for an unknown or missing value.
  static HomeAddedWindow? fromSlug(String? slug) {
    for (final w in values) {
      if (w.slug == slug) return w;
    }
    return null;
  }
}

/// What the "recently added" chips chose: a preset or a range of local days.
sealed class HomeAddedChoice {
  const HomeAddedChoice();

  /// The choice with [slug] (a preset slug or `YYYYMMDD-YYYYMMDD`); null for
  /// a missing, malformed or reversed one.
  static HomeAddedChoice? fromSlug(String? slug) {
    if (slug == null) return null;
    final preset = HomeAddedWindow.fromSlug(slug);
    if (preset != null) return HomeAddedPreset(preset);
    return HomeAddedRange.fromSlug(slug);
  }

  String get slug;
}

/// One of the five presets.
class HomeAddedPreset extends HomeAddedChoice {
  const HomeAddedPreset(this.window);

  final HomeAddedWindow window;

  @override
  String get slug => window.slug;

  @override
  bool operator ==(Object other) =>
      other is HomeAddedPreset && other.window == window;

  @override
  int get hashCode => window.hashCode;
}

/// A range of whole local days, [start] to [endInclusive] (local midnights).
class HomeAddedRange extends HomeAddedChoice {
  HomeAddedRange(DateTime start, DateTime endInclusive)
    : start = DateTime(start.year, start.month, start.day),
      endInclusive = DateTime(
        endInclusive.year,
        endInclusive.month,
        endInclusive.day,
      );

  final DateTime start;
  final DateTime endInclusive;

  static final _pattern = RegExp(r'^(\d{8})-(\d{8})$');

  /// Parses `YYYYMMDD-YYYYMMDD`; null when malformed, not a real date or
  /// reversed.
  static HomeAddedRange? fromSlug(String slug) {
    final m = _pattern.firstMatch(slug);
    if (m == null) return null;
    final a = _parseDay(m.group(1)!);
    final b = _parseDay(m.group(2)!);
    if (a == null || b == null || b.isBefore(a)) return null;
    return HomeAddedRange(a, b);
  }

  static DateTime? _parseDay(String s) {
    final y = int.parse(s.substring(0, 4));
    final mo = int.parse(s.substring(4, 6));
    final d = int.parse(s.substring(6, 8));
    final day = DateTime(y, mo, d);
    // DateTime rolls 31 Feb over to March: reject what did not round trip.
    if (day.year != y || day.month != mo || day.day != d) return null;
    return day;
  }

  @override
  String get slug => '${_ymd(start)}-${_ymd(endInclusive)}';

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}'
      '${d.month.toString().padLeft(2, '0')}'
      '${d.day.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is HomeAddedRange &&
      other.start == start &&
      other.endInclusive == endInclusive;

  @override
  int get hashCode => Object.hash(start, endInclusive);
}

/// The oldest `added_at` (epoch ms) that [window] includes; null for
/// [HomeAddedWindow.all]. Same wall-clock time N calendar days ago.
int? addedWindowSince(HomeAddedWindow window, DateTime now) {
  final days = window.days;
  if (days == null) return null;
  return DateTime(
    now.year,
    now.month,
    now.day - days,
    now.hour,
    now.minute,
    now.second,
    now.millisecond,
  ).millisecondsSinceEpoch;
}

/// `added_at >= since` and `added_at < until` of [choice] at [now]; null is
/// no bound. A range covers whole days: from midnight of its first day to
/// midnight of the day after its last (calendar arithmetic, DST safe).
({int? since, int? until}) addedChoiceBounds(
  HomeAddedChoice choice,
  DateTime now,
) => switch (choice) {
  HomeAddedPreset(:final window) => (
    since: addedWindowSince(window, now),
    until: null,
  ),
  HomeAddedRange(:final start, :final endInclusive) => (
    since: start.millisecondsSinceEpoch,
    until: DateTime(
      endInclusive.year,
      endInclusive.month,
      endInclusive.day + 1,
    ).millisecondsSinceEpoch,
  ),
};

/// The smallest window that still holds the newest track added
/// ([newestAddedAt]); [HomeAddedWindow.all] when there is none or it is older
/// than 30 days.
HomeAddedWindow defaultAddedWindow(int? newestAddedAt, DateTime now) {
  if (newestAddedAt == null) return HomeAddedWindow.all;
  for (final w in HomeAddedWindow.values) {
    final since = addedWindowSince(w, now);
    if (since != null && since <= newestAddedAt) return w;
  }
  return HomeAddedWindow.all;
}
