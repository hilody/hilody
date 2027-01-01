/// Which of the results of a playing source is the song the user asked for.
/// Only a result that cannot be mistaken is sure; everything else is the
/// user's choice.
library;

import '../../../foundation/text/text_fold.dart';
import '../../../library/domain/scan/artist_split.dart';
import '../../../library/domain/song_lookup/song_candidate.dart';
import '../../../library/domain/song_lookup/song_match.dart';

/// The song to find a playable version of.
class WantedSong {
  const WantedSong({
    required this.title,
    this.artist = '',
    this.album = '',
    this.durationMs,
  });

  final String title;
  final String artist;
  final String album;
  final int? durationMs;
}

/// What a source or the library says about one version.
class PlayListing {
  const PlayListing({
    required this.title,
    this.artists = const [],
    this.album = '',
    this.durationMs,
  });

  final String title;
  final List<String> artists;
  final String album;
  final int? durationMs;
}

class PlayMatch<T> {
  const PlayMatch(
    this.item, {
    required this.sure,
    required this.sameSong,
    required this.match,
  });

  final T item;

  /// The same recording beyond doubt: it may play without asking.
  final bool sure;

  /// The same base title: a version of this song, maybe another one.
  final bool sameSong;

  final SongMatch match;
}

/// Words that name another recording of a song.
final _takeWords = [
  for (final word in const [
    'live',
    'karaoke',
    'instrumental',
    'beat',
    'remix',
    'acoustic',
    'demo',
    'cover',
    r'sped[ _-]?up',
    'slowed',
    'nightcore',
    '8d',
    'hát lại',
    'nhạc sống',
  ])
    RegExp(
      '(?<![\\p{L}\\p{M}\\p{N}])(?:$word)(?![\\p{L}\\p{M}\\p{N}])',
      caseSensitive: false,
      unicode: true,
    ),
];

/// Words of a title note that says nothing about the recording.
const _harmless = {
  'official',
  'music',
  'video',
  'audio',
  'mv',
  'lyric',
  'lyrics',
  'visualizer',
  'hd',
  'hq',
  '4k',
};

final _spaces = RegExp(r'\s+');
final _note = RegExp(r'[(\[【]([^()\[\]【】]{0,200})[)\]】]');
final _notWord = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);
final _channelSuffix = RegExp(
  r' ?- ?topic$| ?vevo$|(?<![\p{L}\p{N}])official(?![\p{L}\p{N}])',
  caseSensitive: false,
  unicode: true,
);

bool _onlyHarmless(String text) {
  final words = text
      .toLowerCase()
      .replaceAll('m/v', 'mv')
      .split(_notWord)
      .where((w) => w.isNotEmpty);
  return words.isNotEmpty && words.every(_harmless.contains);
}

String _channel(String name) {
  final cleaned = name
      .replaceAll(_spaces, ' ')
      .trim()
      .replaceAll(_channelSuffix, '')
      .trim();
  return cleaned.isEmpty ? name : cleaned;
}

String _key(String text) => foldDiacritics(songExactKey(text));

/// [title] as a source writes it, without the parts that only advertise it:
/// a leading "{artist} - " of the wanted artist, and notes made of [_harmless]
/// words.
String _songTitle(String title, Set<String> wantedArtists) {
  var text = title.replaceAll(_spaces, ' ').trim();
  final dash = text.indexOf(' - ');
  if (dash > 0 && wantedArtists.contains(_key(text.substring(0, dash)))) {
    text = text.substring(dash + 3);
  }
  text = text.replaceAllMapped(_note, (m) => _onlyHarmless(m[1]!) ? '' : m[0]!);
  final bar = text.indexOf('|');
  if (bar > 0 && _onlyHarmless(text.substring(bar + 1))) {
    text = text.substring(0, bar);
  }
  text = text.replaceAll(_spaces, ' ').trim();
  return text.isEmpty ? title : text;
}

/// [items] judged against [wanted]: sure ones first, then as
/// [rankSongMatches] orders them.
List<PlayMatch<T>> rankPlayVersions<T>(
  WantedSong wanted,
  List<T> items,
  PlayListing Function(T item) listing, {
  ArtistSplitRules? rules,
}) {
  final query = songLookupQuery(wanted.title, wanted.artist, rules: rules);
  final wantedArtists = {
    _key(wanted.artist),
    _key(query.artist),
    for (final name in splitForCompare(wanted.artist, rules)) _key(name),
  }..remove('');
  final own = '${wanted.title}\n${wanted.album}\n${wanted.artist}';
  final base = songBaseKey(query.title);

  final byCandidate = <SongCandidate, ({T item, bool missingTake})>{};
  for (final item in items) {
    final theirs = listing(item);
    final said =
        '${theirs.title}\n${theirs.album}\n${theirs.artists.join('\n')}';
    var version = '';
    var missingTake = false;
    for (final word in _takeWords) {
      final found = word.firstMatch(said);
      if (found != null && !word.hasMatch(own)) version = found[0]!;
      if (found == null && word.hasMatch(own)) missingTake = true;
    }
    byCandidate[SongCandidate(
      id: '${byCandidate.length}',
      title: _songTitle(theirs.title, wantedArtists),
      artists: [for (final a in theirs.artists) _channel(a)],
      durationMs: theirs.durationMs,
      version: version,
    )] = (
      item: item,
      missingTake: missingTake,
    );
  }

  final matches = [
    for (final match in rankSongMatches(
      query: query,
      candidates: byCandidate.keys.toList(),
      durationMs: wanted.durationMs,
      rules: rules,
    ))
      PlayMatch<T>(
        byCandidate[match.candidate]!.item,
        sure:
            match.level == SongMatchLevel.match &&
            !byCandidate[match.candidate]!.missingTake,
        sameSong: songBaseKey(match.candidate.title) == base,
        match: match,
      ),
  ];
  return [...matches.where((m) => m.sure), ...matches.where((m) => !m.sure)];
}
