/// How well a lookup result fits the song. It only orders the results, labels
/// them and ticks boxes in advance; it never picks one.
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
  const SongMatch(
    this.candidate,
    this.level, {
    this.reasons = const [],
    this.offSeconds,
  });

  final SongCandidate candidate;
  final SongMatchLevel level;
  final List<SongMatchReason> reasons;

  /// With [SongMatchReason.durationOff].
  final int? offSeconds;
}

// Only for text whose spaces are collapsed: with `\s*`, or an unbounded
// bracket, a long tag takes quadratic time.
final _feat = RegExp(
  r' ?[(\[] ?(?:feat|ft|featuring)\b\.?[^)\]]{0,300}[)\]]| (?:feat|ft)\. .*$',
  caseSensitive: false,
);
// Any spelling, for the tick only: a false hit costs one tap. Latin letters
// around it make another word ("Left", "Feature").
final _guest = RegExp(
  r'(?<![\p{Script=Latin}\p{N}])(?:feat|ft|featuring)'
  r'(?![\p{Script=Latin}\p{N}])',
  caseSensitive: false,
  unicode: true,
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

/// What the search fields start with: the title without a "feat." part and the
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

/// The seconds two lengths are said to differ by. Rounded up past the
/// tolerance, so "off" never reads as a difference that would still match.
int songOffSeconds(int diffMs) => diffMs <= _durationToleranceMs
    ? (diffMs / 1000).round()
    : (diffMs / 1000).ceil();

/// What names the other take: the source's note, else the first album.
String songVersionNote(SongCandidate c) =>
    c.version.isNotEmpty && !_harmlessVersions.contains(c.version.toLowerCase())
    ? c.version
    : c.releases.firstOrNull?.album ?? '';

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
  final reasons = [
    if (!titleFits) SongMatchReason.otherTitle,
    if (noArtist)
      SongMatchReason.noArtist
    else if (!artistFits)
      SongMatchReason.otherArtist,
    if (_isOtherVersion(c, [query.title, ...albums]))
      SongMatchReason.otherVersion,
    if (off == null)
      SongMatchReason.durationUnknown
    else if (!close)
      SongMatchReason.durationOff,
    if (otherAlbum) SongMatchReason.otherAlbum,
  ];
  // Without an artist only the length can vouch for a title.
  final fits = titleFits && (noArtist ? close : artistFits);
  return SongMatch(
    c,
    !fits
        ? SongMatchLevel.other
        : reasons.isEmpty
        ? SongMatchLevel.match
        : SongMatchLevel.possible,
    reasons: reasons,
    offSeconds: off != null && !close ? songOffSeconds(off) : null,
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

/// Whether the title and artist of [match] may be ticked in advance: a match
/// whose title is right down to its accents and that names exactly the song's
/// artists ([songArtists], the non-blank artist texts the song holds; the
/// searched artist without one). Neither the searched title nor any of
/// [songTitles] may name a guest.
bool mayPreTick(
  SongMatch match, {
  required SongQuery query,
  List<String> songTitles = const [],
  List<String> songArtists = const [],
  ArtistSplitRules? rules,
}) {
  if (match.level != SongMatchLevel.match) return false;
  if (songExactKey(match.candidate.title) != songExactKey(query.title)) {
    return false;
  }
  // A "feat." in a title names artists that are not compared here.
  if ([query.title, ...songTitles].any((t) => _guest.hasMatch(unorm.nfkc(t)))) {
    return false;
  }
  final theirs = songArtistKeys(match.candidate.artists, rules);
  var own = [
    for (final a in songArtists)
      if (!_isBlankArtist(a)) a,
  ];
  if (own.isEmpty) own = [query.artist];
  return own.every((a) {
    final mine = songArtistKeys([a], rules);
    return mine.length == theirs.length && mine.containsAll(theirs);
  });
}
