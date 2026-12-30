/// The groups and the order of the picker's one list of every source. It only
/// places results; it never picks or hides one.
library;

import '../../../library/domain/duration_delta.dart';
import '../../../library/domain/song_lookup/song_match.dart';
import '../../../library/domain/song_lookup/song_rows.dart';
import '../lyrics.dart';
import 'lyrics_candidate.dart';
import 'lyrics_match.dart';
import 'lyrics_match_keys.dart';
import 'online_search_state.dart';

// One bracketed note with no note inside it.
final _note = RegExp(
  r'\([^()]*\)|\[[^\[\]]*\]|\{[^{}]*\}|【[^【】]*】'
  r'|「[^「」]*」|『[^『』]*』',
);

/// Every name in [artist] and [artists]; "IU (아이유)" is known by each of its
/// two names and by both together.
Set<String> _names(String? artist, List<String> artists) => {
  for (final a in [?artist, ...artists])
    for (final form in [
      a,
      a.replaceAll(_note, ' '),
      for (final m in _note.allMatches(a)) m[0]!.substring(1, m[0]!.length - 1),
    ])
      for (final name in artistNameKeys(form, const []))
        if (!isUnknownArtist(name)) name,
};

/// [text] (normalised) without the last whole-word occurrence of each name,
/// longest first, a "the" before it included. [text] when nothing is left.
String _without(String text, Set<String> names) {
  var out = ' $text ';
  for (final name
      in names.toList()..sort((a, b) => b.length.compareTo(a.length))) {
    final at = out.lastIndexOf(' $name ');
    if (at < 0) continue;
    final the = out.substring(0, at).endsWith(' the');
    out = out.replaceRange(the ? at - 4 : at, at + name.length + 1, '');
  }
  out = out.trim();
  return out.isEmpty ? text : out;
}

/// What names the song in [raw] once the notes about the take are gone, with
/// and without the artists' names, and whether it had such a note. A note is a
/// bracket or what follows " - ", unless it only names an artist or is noise to
/// [normalizeTitle] (featuring, remaster, video…). The same for the text
/// searched and for a result's title, so a live take and the original meet from
/// either side.
({Set<String> keys, bool noted}) _take(String raw, Set<String> names) {
  var noted = false;
  bool artistOnly(String part) {
    final plain = normalizeTitle(part);
    return names.any((n) => plain == n || plain == 'the $n');
  }

  void note(String part) =>
      noted |= !artistOnly(part) && normalizeTitle('x ($part)') != 'x';

  var text = raw;
  while (text.contains(_note)) {
    text = text.replaceAllMapped(_note, (m) {
      note(m[0]!.substring(1, m[0]!.length - 1));
      return ' ';
    });
  }
  var dash = text.indexOf(' - ');
  // Only the artist stands before it: the song follows.
  while (dash > 0 && artistOnly(text.substring(0, dash))) {
    text = text.substring(dash + 3);
    dash = text.indexOf(' - ');
  }
  if (dash > 0 && normalizeTitle(text.substring(0, dash)).isNotEmpty) {
    note(text.substring(dash + 3));
    text = text.substring(0, dash);
  }
  final plain = normalizeTitle(text);
  return (
    keys: {songBaseKey(plain), songBaseKey(_without(plain, names))}..remove(''),
    noted: noted,
  );
}

bool _titleFits(String mine, String theirs) =>
    joinedTitle(mine) == joinedTitle(theirs) ||
    atLeast(similarity(mine, theirs), titleSimilarityMin);

/// The group of [match] for the searched [text], of a song by [artist] /
/// [artists].
// shortcut: an artist typed into the text that neither the song nor the result
// knows stays part of the title and puts the result under "other".
SongRowGroup pickerGroupOf(
  String text,
  LyricsMatch match, {
  String? artist,
  List<String> artists = const [],
}) {
  if (match.rejected) return SongRowGroup.other;
  final candidate = match.candidate;
  final typed = normalizeTitle(text);
  final theirs = _names(candidate.artist, const []);
  final all = {...theirs, ..._names(artist, artists)};
  bool typedHas(String name) => ' $typed '.contains(' $name ');
  if (!theirs.any(typedHas) && all.any(typedHas)) return SongRowGroup.other;

  final mine = _take(text, all);
  final found = _take(candidate.title, all);
  final sameSong = mine.keys.intersection(found.keys).isNotEmpty;
  // Said before the likeness: a long title hardly changes with "(Live)".
  if (sameSong && mine.noted != found.noted) return SongRowGroup.otherVersion;

  final title = normalizeTitle(
    searchTitle(candidate.title, artist: candidate.artist),
  );
  final fits = {
    typed,
    _without(typed, theirs),
    _without(typed, all),
  }.any((form) => _titleFits(form, title));
  if (fits) {
    final delta = match.delta;
    return delta != null && delta > maxDurationDelta
        ? SongRowGroup.otherVersion
        : SongRowGroup.main;
  }
  return sameSong ? SongRowGroup.otherVersion : SongRowGroup.other;
}

/// Where one result stands. Everything is taken when the result arrives, so
/// lyrics fetched later never move it.
class PickerRow {
  PickerRow({
    required this.ref,
    required this.group,
    required this.rejected,
    required LyricsBody? body,
    required this.delta,
    required this.source,
    required this.position,
    this.more = false,
  }) : kind = _kindRank(body);

  const PickerRow._(
    this.ref,
    this.group,
    this.rejected,
    this.kind,
    this.delta,
    this.source,
    this.position,
    this.more,
  );

  final ResultRef ref;
  final SongRowGroup group;
  final bool rejected;

  /// Karaoke 0, synced 1, plain 2, instrumental 3, not known yet 4.
  final int kind;
  final Duration? delta;

  /// The source's place in the order asked.
  final int source;

  /// The place in the source's own answer.
  final int position;

  /// Came after the list stopped moving.
  final bool more;

  PickerRow _as({required bool more}) =>
      PickerRow._(ref, group, rejected, kind, delta, source, position, more);
}

int _kindRank(LyricsBody? body) {
  if (body == null) return 4;
  if (body.instrumental && !body.hasLyrics) return 3;
  return switch (body.kind) {
    LyricsKind.karaoke => 0,
    LyricsKind.synced => 1,
    LyricsKind.plain => 2,
  };
}

int _compare(PickerRow a, PickerRow b) {
  var by = a.group.index - b.group.index;
  if (by != 0) return by;
  if (a.rejected != b.rejected) return a.rejected ? 1 : -1;
  by = a.kind - b.kind;
  if (by != 0) return by;
  final x = a.delta;
  final y = b.delta;
  if (x != y) {
    if (x == null) return 1;
    if (y == null) return -1;
    return x.compareTo(y);
  }
  by = a.source - b.source;
  return by != 0 ? by : a.position - b.position;
}

/// [shown] with [fresh] added. While [resort] (or with nothing shown) they are
/// all ordered together; after that [shown] stays as it is and [fresh] is
/// ordered among itself at the end.
List<PickerRow> mergePickerRows(
  List<PickerRow> shown,
  List<PickerRow> fresh, {
  required bool resort,
}) {
  if (resort || shown.isEmpty) {
    return [for (final r in shown.followedBy(fresh)) r._as(more: false)]
      ..sort(_compare);
  }
  return [
    ...shown,
    ...[for (final r in fresh) r._as(more: true)]..sort(_compare),
  ];
}
