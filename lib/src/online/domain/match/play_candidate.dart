/// Which of the results of a playing source is the song the user asked for.
/// Only a result that cannot be mistaken is sure; everything else is the
/// user's choice.
library;

import 'package:unorm_dart/unorm_dart.dart' as unorm;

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

/// Words that name another recording of a song. Latin and Vietnamese ones
/// match whole words only.
final _takeWords = [
  for (final word in const [
    'live',
    r'live[ _-]?shows?',
    'concerts?',
    'unplugged',
    'ao vivo',
    'en vivo',
    'karaok[eê]',
    'instrumentals?',
    'beats?',
    r'remix(?:es|ed)?',
    'mashups?',
    'acoustic',
    'piano',
    r'lo[ _-]?fi',
    'demos?',
    'covers?',
    r'spee?d[ _-]?up',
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
  // Japanese and Korean write no spaces between words. The neighbours ruled
  // out make another word of it: "drive", "library".
  RegExp('(?<![ァ-ヺー])ライブ(?!ラ)'),
  RegExp('(?<![가-힣])라이브(?!러)'),
  RegExp('カラオケ'),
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

/// The "feat." parts [rankSongMatches] leaves out of a title before comparing:
/// bracketed, or from "feat." to the end.
final _feat = RegExp(
  r'[(\[] ?(?:feat|ft|featuring)\b\.?([^)\]]{0,300})[)\]]| (?:feat|ft)\. (.*)$',
  caseSensitive: false,
);

/// "(with X)" names a guest as "(feat. X)" does. Only in brackets: elsewhere
/// "with" is a word of the name.
final _withGuest = RegExp(r'([(\[] ?)with(?= )', caseSensitive: false);

String _asFeat(String title) =>
    unorm.nfkc(title).replaceAllMapped(_withGuest, (m) => '${m[1]}feat.');

/// What stands between the parts of "{title} | OFFICIAL MV | {artist}".
final _bar = RegExp('[|｜]');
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

/// The "{artist} - " that opens [title], when it names the wanted artist.
String? _leadingArtist(String title, Set<String> wantedArtists) {
  final text = title.replaceAll(_spaces, ' ').trim();
  final dash = text.indexOf(' - ');
  if (dash <= 0) return null;
  final name = text.substring(0, dash);
  return wantedArtists.contains(_key(name)) ? name : null;
}

/// [title] as a source writes it, without the parts that only advertise it:
/// a leading "{artist} - " of the wanted artist, and notes made of [_harmless]
/// words.
String _songTitle(String title, Set<String> wantedArtists) {
  var text = title.replaceAll(_spaces, ' ').trim();
  final lead = _leadingArtist(text, wantedArtists);
  if (lead != null) text = text.substring(lead.length + 3);
  text = text.replaceAllMapped(_note, (m) => _onlyHarmless(m[1]!) ? '' : m[0]!);
  final bar = text.indexOf('|');
  if (bar > 0 && _onlyHarmless(text.substring(bar + 1))) {
    text = text.substring(0, bar);
  }
  text = text.replaceAll(_spaces, ' ').trim();
  return text.isEmpty ? title : text;
}

/// [title] when only one of its parts is more than advertising or the wanted
/// artist; [title] itself otherwise.
String _onlyPart(String title, Set<String> wantedArtists) {
  final parts = [
    for (final part in title.split(_bar))
      if (part.trim().isNotEmpty &&
          !_onlyHarmless(part) &&
          !wantedArtists.contains(_key(part)))
        part.trim(),
  ];
  return parts.length == 1 ? parts.single : title;
}

/// Everyone [artists] and the "feat." parts of [title] name. Whatever else
/// follows an unbracketed "feat." comes along, so it reads as a stranger.
Set<String> _people(
  String title,
  Iterable<String> artists,
  ArtistSplitRules? rules,
) {
  final plain = unorm.nfkc(title).replaceAll(_spaces, ' ');
  return {
    for (final value in [
      ...artists,
      for (final m in _feat.allMatches(plain)) m[1] ?? m[2]!,
    ])
      for (final name in splitForCompare(value, rules)) _key(name),
  };
}

/// [items] judged against [wanted]: sure ones first, then as
/// [rankSongMatches] orders them.
///
/// [wholeAnswer] says [items] are everything one source answered. Only then may
/// a result be sure though its artist list names a guest the wanted song does
/// not: a browse source often leaves guests out, and the answer can show that
/// the song has no other lineup. A few Library songs show no such thing.
List<PlayMatch<T>> rankPlayVersions<T>(
  WantedSong wanted,
  List<T> items,
  PlayListing Function(T item) listing, {
  ArtistSplitRules? rules,
  bool wholeAnswer = false,
}) {
  final wantedTitle = _asFeat(wanted.title);
  final query = songLookupQuery(wantedTitle, wanted.artist, rules: rules);
  final wantedArtists = {
    _key(wanted.artist),
    _key(query.artist),
    for (final name in splitForCompare(wanted.artist, rules)) _key(name),
  }..remove('');
  final own = '${wanted.title}\n${wanted.album}\n${wanted.artist}';
  final base = songBaseKey(query.title);
  // A take word in the song's own name ("Live Forever") says nothing about the
  // recording, so there only the album and the channel tell.
  final name = query.title.split(RegExp(r' - |[(\[]')).first.trim();
  final named = _takeWords.where((w) => w.hasMatch(name)).toList();
  final ownNotes = '${wanted.album.replaceAll(name, '')}\n${wanted.artist}';
  final ownPeople = _people(wantedTitle, [wanted.artist], rules);

  final byCandidate = <SongCandidate, ({T item, bool doubtful})>{};
  // Who sings each version of this song by the wanted artist, and the results
  // that are sure only while they all agree.
  final lineups = <Set<String>>[];
  final guests = <SongCandidate, Set<String>>{};
  for (final item in items) {
    final theirs = listing(item);
    final said =
        '${theirs.title}\n${theirs.album}\n${theirs.artists.join('\n')}';
    var version = '';
    var doubtful = false;
    for (final word in _takeWords) {
      final found = word.firstMatch(said);
      if (found != null && !word.hasMatch(own)) version = found[0]!;
      if (found == null && word.hasMatch(own)) doubtful = true;
    }
    final plain = _songTitle(_asFeat(theirs.title), wantedArtists);
    final title = _onlyPart(plain, wantedArtists);
    final artists = [for (final a in theirs.artists) _channel(a)];
    // A title picked out of its parts is a guess, and a guest only one side
    // names is another recording.
    // The artist cut from the front of the title still names its people.
    final lead = _leadingArtist(theirs.title, wantedArtists);
    final people = _people(title, [...artists, ?lead], rules);
    final samePeople =
        people.length == ownPeople.length && people.containsAll(ownPeople);
    final album = _key(theirs.album);
    // Guests in a list of their own, after the wanted artist: not in the title
    // or the album, and not read out of one channel name.
    final listedGuests =
        wholeAnswer &&
        !samePeople &&
        ownPeople.length == 1 &&
        people.containsAll(ownPeople) &&
        ownPeople.containsAll(_people(title, [?lead], rules)) &&
        !_feat.hasMatch(_asFeat(theirs.album)) &&
        !people.any((p) => !ownPeople.contains(p) && album.contains(p)) &&
        wantedArtists.contains(_key(artists.first));
    final notes =
        '${theirs.album.replaceAll(name, '')}\n${theirs.artists.join('\n')}';
    if (named.any((w) => w.hasMatch(notes) && !w.hasMatch(ownNotes)) ||
        title != plain ||
        !samePeople && !listedGuests) {
      doubtful = true;
    }
    final candidate = SongCandidate(
      id: '${byCandidate.length}',
      title: title,
      artists: artists,
      durationMs: theirs.durationMs,
      version: version,
    );
    byCandidate[candidate] = (item: item, doubtful: doubtful);
    // A video title may hold more than the name ("Hello Official Video").
    if (people.containsAll(ownPeople) &&
        (songBaseKey(title) == base ||
            version.isEmpty && _key(title).contains(base))) {
      lineups.add(people);
    }
    if (listedGuests) guests[candidate] = people;
  }
  // Another lineup anywhere in the answer, at any length and of any take, means
  // the guests may be what tells two recordings apart.
  for (final MapEntry(key: candidate, value: people) in guests.entries) {
    if (lineups.any(
      (other) => other.length != people.length || !other.containsAll(people),
    )) {
      byCandidate[candidate] = (
        item: byCandidate[candidate]!.item,
        doubtful: true,
      );
    }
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
            !byCandidate[match.candidate]!.doubtful,
        sameSong: songBaseKey(match.candidate.title) == base,
        match: match,
      ),
  ];
  return [...matches.where((m) => m.sure), ...matches.where((m) => !m.sure)];
}
