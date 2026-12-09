import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../library/domain/scan/artist_split.dart';
import '../../../media/domain/library_keys.dart';
import 'lyrics_artist_names.dart';
import 'lyrics_candidate.dart';

// Letters, digits and combining marks (Thai or Devanagari vowels are marks)
// are kept; everything else separates words.
final _separators = RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true);
final _apostrophes = RegExp('[\'’‘ʼ`´]');

// A bracketed part: () [] {} and the CJK pairs 【】 「」 『』.
final _groups = RegExp(
  r'\([^()]*\)|\[[^\[\]]*\]|\{[^{}]*\}|【[^【】]*】'
  r'|「[^「」]*」|『[^『』]*』',
);

// Content of a bracket or ` - ` suffix that is noise, after folding.
// Never here: live, remix, acoustic, instrumental, version, cover, demo,
// karaoke; those name another recording.
const _videoWords =
    'official|music|lyrics?|audio|video|visuali[sz]er|mv|hd|hq|4k';
final _noise = RegExp(
  '^(?:(?:feat|ft|featuring|with)\\b.*'
  '|(?:$_videoWords)(?:\\s+(?:$_videoWords))*'
  r'|(?:\d{4}\s+)?remaster(?:ed)?(?:\s+\d{4})?'
  r'|mono|stereo|radio edit)$',
);

const _dash = ' - ';

bool _isNoise(String content) => _noise.hasMatch(content.trim());

String _plain(String text) => text.replaceAll(_separators, ' ').trim();

/// Fullwidth ASCII (U+FF01-FF5E) as ASCII and the ideographic space as a
/// space, so `ＡＢＣ` equals `ABC`.
String _halfwidth(String text) {
  final out = StringBuffer();
  for (final r in text.runes) {
    if (r >= 0xFF01 && r <= 0xFF5E) {
      out.writeCharCode(r - 0xFEE0);
    } else if (r == 0x3000) {
      out.write(' ');
    } else {
      out.writeCharCode(r);
    }
  }
  return out.toString();
}

// reuse-ok: text-fold: full-width to sort form, not diacritic folding
String _fold(String text) => sortForm(_halfwidth(text));

/// The title as compared: folded, `&` as `and`, apostrophes dropped, bracketed
/// or ` - ` suffix noise (featuring, official or lyric video, remaster, mono
/// or stereo, radio edit) removed unless nothing would be left, punctuation as
/// single spaces. A title of punctuation only keeps it.
String normalizeTitle(String title) {
  final folded = _fold(title)
      .replaceAll('&', ' and ')
      .replaceAll(_apostrophes, '');
  var stripped = folded.replaceAllMapped(
    _groups,
    (m) => _isNoise(m[0]!.substring(1, m[0]!.length - 1)) ? ' ' : m[0]!,
  );
  var cut = stripped.lastIndexOf(_dash);
  while (cut > 0 && _isNoise(stripped.substring(cut + _dash.length))) {
    final head = stripped.substring(0, cut);
    if (_plain(head).isEmpty) break;
    stripped = head;
    cut = stripped.lastIndexOf(_dash);
  }
  final result = _plain(stripped);
  if (result.isNotEmpty) return result;
  final fallback = _plain(folded);
  return fallback.isEmpty ? folded.trim() : fallback;
}

final _headDash = RegExp(r'\s[-–—]\s');
final _tailDash = RegExp(r'\s[-–—]\s(?!.*\s[-–—]\s)');
// The last ` | ` or fullwidth ` ｜ ` (spaces on both sides).
final _tailPipe = RegExp(r'\s[|｜]\s(?!.*\s[|｜]\s)');
// Only `ft.` / `feat.` (with the dot) or `featuring`, so `Six Ft Under` stays,
// and never across a ` - `, so `Artist ft. X - Title` keeps its title.
final _trailingFeat = RegExp(
  r'\s+(?:feat\.|ft\.|featuring)\s+(?:(?!\s[-–—]\s)[^()\[\]])*$',
  caseSensitive: false,
);
final _withWord = RegExp(r'^\s*with\b');

// Noise of a title being searched. `(With Me)` is part of a real title there
// (the shared noise set drops it for comparing only).
bool _isSearchNoise(String folded) =>
    !_withWord.hasMatch(folded) && _isNoise(folded);

// Longer titles are not cleaned: the regexes below backtrack quadratically.
const _maxCleanLength = 500;
final _channelTopic = RegExp(r'\s+-\s+topic$', caseSensitive: false);
final _channelVevo = RegExp(r'(?<=\S)vevo$', caseSensitive: false);
final _spaces = RegExp(r'\s{2,}');

/// An artist as sent to a lyrics plugin: a YouTube channel suffix (` - Topic`,
/// trailing `VEVO`) removed, else unchanged.
String searchArtist(String artist) {
  final cut = artist
      .trim()
      .replaceFirst(_channelTopic, '')
      .replaceFirst(_channelVevo, '')
      .trim();
  return cut.isEmpty ? artist.trim() : cut;
}

/// A title as searched and ranked: bracketed, ` - ` or ` | ` suffix noise and a
/// trailing `ft. X` removed, and an `Artist - ` head removed when it names the
/// track's artist ([artist], [artists] or a part of [artist]). Case and
/// diacritics stay as written. Never cuts live, remix, acoustic or other
/// words that name another recording. An empty result gives [title] trimmed.
/// Not used for the cache key (that keeps the raw tags).
String searchTitle(
  String title, {
  String? artist,
  List<String> artists = const [],
}) {
  final original = title.trim();
  if (original.length > _maxCleanLength) return original;
  var text = original.replaceAllMapped(
    _groups,
    (m) => _isSearchNoise(_fold(m[0]!.substring(1, m[0]!.length - 1)))
        ? ' '
        : m[0]!,
  );
  // A trailing ` - noise` or ` | noise` segment, however they alternate.
  for (;;) {
    final m = [_tailDash.firstMatch(text), _tailPipe.firstMatch(text)].nonNulls
        .fold<RegExpMatch?>(
          null,
          (best, m) => best == null || m.start > best.start ? m : best,
        );
    if (m == null || !_isSearchNoise(_fold(text.substring(m.end)))) break;
    final head = text.substring(0, m.start).trim();
    if (head.isEmpty) break;
    text = head;
  }
  text = text.replaceFirst(_trailingFeat, '').trim();
  final names = artistNameKeys(artist, artists);
  final head = _headDash.firstMatch(text);
  if (head != null &&
      names.contains(foldArtist(_dropFeat(text.substring(0, head.start))))) {
    text = text.substring(head.end);
  }
  text = text.replaceAll(_spaces, ' ').trim();
  return text.isEmpty ? original : text;
}

String _dropFeat(String text) => text.replaceFirst(_trailingFeat, '');

/// Every folded name the track's artist goes by: [artist] and [artists] as
/// written, without a channel suffix, and each name inside them. One rule for
/// "does this text name the track's artist".
Set<String> artistNameKeys(String? artist, List<String> artists) => {
  for (final a in [?artist, ...artists]) ...[
    foldArtist(a),
    foldArtist(searchArtist(a)),
    for (final n in remoteArtistNames(a)) foldArtist(searchArtist(n)),
  ],
}..remove('');

/// A streamed video title `Artist - Title` whose channel is not the artist.
typedef VideoTitleSplit = ({String artist, String title});

/// Splits the RAW [title] of a streamed track into the artist it names and
/// the song, when its cleaned form ([searchTitle]) still has a head
/// `Head - Rest` that is not the track's artist and the artist's name occurs
/// nowhere in the raw title (so `Ed Sheeran - Shape of You - Acoustic` from
/// the channel Ed Sheeran never splits, and a channel such as "VP Records"
/// does not hide the real artist). A trailing `ft. X` of the head is dropped.
/// Null when it does not apply.
VideoTitleSplit? splitVideoTitle(
  String title, {
  String? artist,
  List<String> artists = const [],
}) {
  final names = artistNameKeys(artist, artists);
  final foldedRaw = foldArtist(title);
  if (names.any(foldedRaw.contains)) return null;
  final cleaned = searchTitle(title, artist: artist, artists: artists);
  final m = _headDash.firstMatch(cleaned);
  if (m == null) return null;
  final head = _dropFeat(cleaned.substring(0, m.start)).trim();
  final rest = cleaned.substring(m.end).trim();
  if (head.isEmpty || rest.isEmpty || names.contains(foldArtist(head))) {
    return null;
  }
  return (artist: head, title: rest);
}

/// [normalizeTitle] with the spaces removed, so `Night Call` equals
/// `Nightcall`.
String joinedTitle(String normalizedTitle) =>
    normalizedTitle.replaceAll(' ', '');

/// One artist name as compared: folded, `&` as `and`, apostrophes dropped,
/// punctuation as spaces, no leading `the `.
String foldArtist(String name) {
  final folded = _plain(
    _fold(name).replaceAll('&', ' and ').replaceAll(_apostrophes, ''),
  );
  return folded.startsWith('the ') ? folded.substring(4) : folded;
}

/// The first artist of a library tag (`"A; B"` gives `A`), or null.
String? primaryArtist(String? tag) {
  if (tag == null) return null;
  final names = splitArtists([tag]);
  return names.isEmpty ? null : names.first;
}

/// The names inside a remote artist string, cut like a library tag with the
/// default rules plus the matching-only separators ([matchArtistNames]).
List<String> remoteArtistNames(String artist, {ArtistSplitRules? rules}) =>
    matchArtistNames(artist, rules: rules);

/// Key of the online lyrics cache: sha256 hex of
/// `v1|artist|title|album|seconds` over the folded primary artist, the
/// normalised title, the folded album and the rounded duration. Not
/// `tracks.song_key`: that has no album and no duration, so a live take would
/// reuse the studio lyrics. A missing field is empty.
String onlineLyricsCacheKey(LyricsQuery query) {
  final artist = primaryArtist(query.artist);
  final millis = query.duration?.inMilliseconds;
  final fields = [
    artist == null ? '' : foldArtist(artist),
    query.title == null ? '' : normalizeTitle(query.title!),
    query.album == null ? '' : _plain(_fold(query.album!)),
    millis == null ? '' : '${(millis / 1000).round()}',
  ];
  return sha256.convert(utf8.encode('v1|${fields.join('|')}')).toString();
}
