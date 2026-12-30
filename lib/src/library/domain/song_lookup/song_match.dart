/// How well a lookup result fits the song. It only orders and groups the
/// results; it never picks one.
library;

import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../../../foundation/text/text_fold.dart';
import '../scan/artist_split.dart';
import 'song_candidate.dart';

/// Songs further apart in length than this are not the same recording.
const _durationToleranceMs = 3000;

/// The two texts that were sent to the plugin.
class SongQuery {
  const SongQuery({required this.title, this.artist = ''});

  final String title;
  final String artist;
}

/// Best first.
enum SongMatchLevel { match, possible, other }

/// Why a result is below [SongMatchLevel.match].
enum SongMatchReason {
  otherTitle,
  otherArtist,
  noArtist,
  otherVersion,
  durationUnknown,
  durationOff,
  otherAlbum,
}

class SongMatch {
  const SongMatch(this.candidate, this.level, {this.reasons = const []});

  final SongCandidate candidate;
  final SongMatchLevel level;
  final List<SongMatchReason> reasons;
}

// Only for text whose spaces are collapsed: with `\s*`, or an unbounded
// bracket, a long tag takes quadratic time.
final _feat = RegExp(
  r' ?[(\[] ?(?:feat|ft|featuring)\b\.?[^)\]]{0,300}[)\]]| (?:feat|ft)\. .*$',
  caseSensitive: false,
);
final _spaces = RegExp(r'\s+');
final _notWord = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

/// Case, punctuation, spaces and width are ignored; accents are kept.
String songExactKey(String text) {
  final plain = unorm.nfkc(text).toLowerCase();
  final key = plain.replaceAll(_notWord, '');
  // A name made of punctuation only ("!!!") is compared as written.
  return key.isEmpty ? plain.trim() : key;
}

/// [songExactKey] without the "feat." part and without accents (kana voicing
/// marks stay).
String _looseKey(String text) {
  // NFKC first: it turns wide brackets and dots into the ones [_feat] knows.
  final plain = unorm.nfkc(text).replaceAll(_spaces, ' ');
  return foldDiacritics(songExactKey(plain.replaceAll(_feat, '')));
}

const _brackets = {')': '(', ']': '[', '}': '{', '】': '【'};

/// Where [text] ends without its trailing bracketed notes. One pass backwards.
int _beforeNotes(String text, int end) {
  while (true) {
    while (end > 0 && text[end - 1] == ' ') {
      end--;
    }
    if (end == 0) return 0;
    final close = text[end - 1];
    final open = _brackets[close];
    if (open == null) return end;
    var depth = 0;
    var i = end - 1;
    for (; i >= 0; i--) {
      if (text[i] == close) {
        depth++;
      } else if (text[i] == open && --depth == 0) {
        break;
      }
    }
    if (i < 0) return end;
    end = i;
  }
}

/// [_looseKey] of the title without what follows " - " or sits in brackets at
/// its end, so two takes of a song compare equal. The whole title when nothing
/// would be left.
String songBaseKey(String title) {
  final plain = unorm
      .nfkc(title)
      .replaceAll(_spaces, ' ')
      .replaceAll(_feat, '')
      .trim();
  var end = _beforeNotes(plain, plain.length);
  final dash = plain.indexOf(' - ');
  if (dash >= 0 && dash < end) end = _beforeNotes(plain, dash);
  return _looseKey(end == 0 ? plain : plain.substring(0, end));
}

/// The title of a result with its version note, unless the title says it.
String songRowTitle(SongCandidate c) =>
    c.version.isEmpty || _hasWords(c.title, c.version)
    ? c.title
    : '${c.title} · ${c.version}';

// Only for comparing: the text put into the song is never cut at these.
final _compareSeparators = RegExp(
  r'\s*[,&]\s*|\s+[x×]\s+',
  caseSensitive: false,
);

// Store suffixes of one release, not another album.
final _releaseSuffix = RegExp(r' - (?:single|ep) ?$', caseSensitive: false);

String _albumName(String album) =>
    album.replaceAll(_spaces, ' ').replaceFirst(_releaseSuffix, '');

/// [songExactKey] of an album name, without " - Single" or " - EP".
String songAlbumKey(String album) => songExactKey(_albumName(album));

/// The names in [value], split by the user's rules and further at `,` `&` `x`.
List<String> splitForCompare(String value, ArtistSplitRules? rules) => [
  // Collapsed first: the separator patterns are quadratic on runs of spaces.
  for (final name in splitArtists([
    value.replaceAll(_spaces, ' '),
  ], rules: rules))
    ...name.split(_compareSeparators).where((n) => n.isNotEmpty),
];

/// What is sent to the sources: the title without a "feat." part and the
/// first artist the app's split rules find.
SongQuery songLookupQuery(
  String title,
  String artist, {
  ArtistSplitRules? rules,
}) => SongQuery(
  title: title.replaceAll(_spaces, ' ').replaceAll(_feat, '').trim(),
  artist: artist.trim().isEmpty
      ? ''
      : splitArtists([artist], rules: rules).firstOrNull ?? '',
);

/// The names in [values] as compared with their accents.
Set<String> songArtistKeys(Iterable<String> values, ArtistSplitRules? rules) =>
    {
      for (final v in values)
        for (final name in splitForCompare(v, rules)) songExactKey(name),
    };

/// A tag that names nobody.
bool _isBlankArtist(String artist) => const {
  '',
  'unknown',
  'unknown artist',
}.contains(artist.trim().toLowerCase());

const _harmlessVersions = {'explicit', 'clean', 'album version'};
final _otherTake = RegExp(
  r'(?<![\p{L}\p{M}\p{N}])'
  r'(live|karaoke|instrumental|remix|acoustic|demo|cover)'
  r'(?![\p{L}\p{M}\p{N}])',
  caseSensitive: false,
  unicode: true,
);

bool _hasWords(String text, String words) => RegExp(
  r'(?<![\p{L}\p{M}\p{N}])'
  '${RegExp.escape(words)}'
  r'(?![\p{L}\p{M}\p{N}])',
  caseSensitive: false,
  unicode: true,
).hasMatch(text);

/// Whether [c] is another take than the user's song: a note from the source,
/// or a live, karaoke… word on every album. Not when the user's title or album
/// says the same.
bool _isOtherVersion(SongCandidate c, List<String> own) {
  bool said(String words) => own.any((t) => _hasWords(t, words));
  final version = c.version.toLowerCase();
  if (version.isNotEmpty &&
      !_harmlessVersions.contains(version) &&
      !said(version)) {
    return true;
  }
  if (c.releases.isEmpty) return false;
  final words = <String>{};
  for (final release in c.releases) {
    final found = _otherTake.allMatches(release.album);
    if (found.isEmpty) return false;
    words.addAll(found.map((m) => m[1]!.toLowerCase()));
  }
  return !words.every(said);
}

SongMatch _judge(
  SongCandidate c,
  SongQuery query,
  Set<String> albumKeys,
  List<String> albums,
  int? durationMs,
  ArtistSplitRules? rules,
) {
  final titleFits = _looseKey(c.title) == _looseKey(query.title);
  final noArtist = _isBlankArtist(query.artist);
  var artistFits = false;
  if (!noArtist) {
    final theirs = {
      for (final artist in c.artists) ...[
        _looseKey(artist),
        for (final part in splitForCompare(artist, rules)) _looseKey(part),
      ],
    };
    final first = splitForCompare(query.artist, rules).firstOrNull;
    artistFits =
        theirs.contains(_looseKey(query.artist)) ||
        (first != null && theirs.contains(_looseKey(first)));
  }
  final off = durationMs != null && c.durationMs != null
      ? (durationMs - c.durationMs!).abs()
      : null;
  final close = off != null && off <= _durationToleranceMs;
  final released = albumKeys.isEmpty
      ? const <String>{}
      : {for (final r in c.releases) _looseKey(_albumName(r.album))};
  final otherAlbum = !released.containsAll(albumKeys);
  // Another take by the same artist, told only by the title.
  final otherTake =
      !titleFits &&
      artistFits &&
      songBaseKey(c.title) == songBaseKey(query.title);
  final reasons = [
    if (!titleFits && !otherTake) SongMatchReason.otherTitle,
    if (noArtist)
      SongMatchReason.noArtist
    else if (!artistFits)
      SongMatchReason.otherArtist,
    if (otherTake || _isOtherVersion(c, [query.title, ...albums]))
      SongMatchReason.otherVersion,
    if (off == null)
      SongMatchReason.durationUnknown
    else if (!close)
      SongMatchReason.durationOff,
    if (otherAlbum) SongMatchReason.otherAlbum,
  ];
  // Without an artist only the length can vouch for a title.
  final fits = otherTake || titleFits && (noArtist ? close : artistFits);
  return SongMatch(
    c,
    !fits
        ? SongMatchLevel.other
        : reasons.isEmpty
        ? SongMatchLevel.match
        : SongMatchLevel.possible,
    reasons: reasons,
  );
}

/// [candidates] judged and sorted: by level, then the title right down to its
/// accents, then the closer length, then the plugin's order. [albums] are the
/// song's album names (as opened and as drafted); blank ones are ignored.
List<SongMatch> rankSongMatches({
  required SongQuery query,
  required List<SongCandidate> candidates,
  List<String> albums = const [],
  int? durationMs,
  ArtistSplitRules? rules,
}) {
  int rank(SongMatch m) =>
      m.level.index * 2 +
      (songExactKey(m.candidate.title) == songExactKey(query.title) ? 0 : 1);
  int off(SongMatch m) => durationMs == null || m.candidate.durationMs == null
      ? 1 << 40
      : (durationMs - m.candidate.durationMs!).abs();
  final albumKeys = {
    for (final a in albums)
      if (a.trim().isNotEmpty) _looseKey(_albumName(a)),
  };
  final matches = [
    for (final c in candidates)
      _judge(c, query, albumKeys, albums, durationMs, rules),
  ];
  final order = [for (var i = 0; i < matches.length; i++) i]
    ..sort((a, b) {
      var by = rank(matches[a]) - rank(matches[b]);
      if (by == 0) by = off(matches[a]).compareTo(off(matches[b]));
      return by != 0 ? by : a - b;
    });
  return [for (final i in order) matches[i]];
}
