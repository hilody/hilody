/// How well a lookup result fits the song. It only orders the results, labels
/// them and ticks boxes in advance; it never picks one.
library;

import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../../../foundation/text/text_fold.dart';
import '../scan/artist_split.dart';
import 'song_candidate.dart';

/// Songs further apart in length than this are not the same recording.
const songDurationToleranceMs = 3000;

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

final _feat = RegExp(
  r'\s*[(\[]\s*(?:feat|ft|featuring)\b\.?[^)\]]*[)\]]|\s+(?:feat|ft)\.\s.*$',
  caseSensitive: false,
);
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
String _looseKey(String text) =>
    foldDiacritics(songExactKey(text.replaceAll(_feat, '')));

// Only for comparing: the text put into the song is never cut at these.
final _compareSeparators = RegExp(
  r'\s*[,&]\s*|\s+[x×]\s+',
  caseSensitive: false,
);

/// The names in [value], split by the user's rules and further at `,` `&` `x`.
List<String> splitForCompare(String value, ArtistSplitRules? rules) => [
  for (final name in splitArtists([value], rules: rules))
    ...name.split(_compareSeparators).where((n) => n.isNotEmpty),
];

/// A tag that names nobody.
bool isBlankArtist(String artist) => const {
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
  List<String> albums,
  int? durationMs,
  ArtistSplitRules? rules,
) {
  final titleFits = _looseKey(c.title) == _looseKey(query.title);
  final noArtist = isBlankArtist(query.artist);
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
  final close = off != null && off <= songDurationToleranceMs;
  final otherAlbum = albums.any(
    (album) =>
        album.trim().isNotEmpty &&
        !c.releases.any((r) => _looseKey(r.album) == _looseKey(album)),
  );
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
    offSeconds: off != null && !close ? (off / 1000).ceil() : null,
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
  final matches = [
    for (final c in candidates) _judge(c, query, albums, durationMs, rules),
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
/// searched artist without one).
bool mayPreTick(
  SongMatch match, {
  required SongQuery query,
  required String songTitle,
  List<String> songArtists = const [],
  ArtistSplitRules? rules,
}) {
  if (match.level != SongMatchLevel.match) return false;
  if (songExactKey(match.candidate.title) != songExactKey(query.title)) {
    return false;
  }
  // A "feat." in the title names artists that are not compared here.
  if (_feat.hasMatch(query.title) || _feat.hasMatch(songTitle)) return false;
  Set<String> keys(Iterable<String> values) => {
    for (final v in values)
      for (final name in splitForCompare(v, rules)) songExactKey(name),
  };
  final theirs = keys(match.candidate.artists);
  var own = [
    for (final a in songArtists)
      if (!isBlankArtist(a)) a,
  ];
  if (own.isEmpty) own = [query.artist];
  return own.every((a) {
    final mine = keys([a]);
    return mine.length == theirs.length && mine.containsAll(theirs);
  });
}
