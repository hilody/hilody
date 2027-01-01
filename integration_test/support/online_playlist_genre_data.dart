import 'dart:convert';

/// Everything the scripted source answers in the playlist / Xem tất cả /
/// Thể loại self-check, as Dart constants (the Android run cannot read
/// `test/` files). Songs, artists and playlists are popular English ones.
const _songs = <(String, String)>[
  ('Blinding Lights', 'The Weeknd'),
  ('Shape of You', 'Ed Sheeran'),
  ('Levitating', 'Dua Lipa'),
  ('Save Your Tears', 'The Weeknd'),
  ('Starboy', 'The Weeknd'),
  ('Watermelon Sugar', 'Harry Styles'),
  ('As It Was', 'Harry Styles'),
  ('bad guy', 'Billie Eilish'),
  ('Someone You Loved', 'Lewis Capaldi'),
  ('Dance Monkey', 'Tones and I'),
  ('Perfect', 'Ed Sheeran'),
  ('Circles', 'Post Malone'),
];

const _playlists = <String>[
  'Today’s Top Hits',
  'RapCaviar',
  'All Out 2010s',
  'Rock Classics',
  'Chill Hits',
  'Mood Booster',
  'Viva Latino',
  'Beast Mode',
];

const _artists = <String>[
  'The Weeknd',
  'Ed Sheeran',
  'Dua Lipa',
  'Harry Styles',
  'Billie Eilish',
  'Post Malone',
];

/// Track [i] of the list [prefix]; past the 12 titles they repeat with a
/// counter.
Map<String, Object?> track(String prefix, int i) {
  final (title, artist) = _songs[i % _songs.length];
  return {
    'kind': 'track',
    'id': '$prefix-$i',
    'title': i < _songs.length ? title : '$title (${i ~/ _songs.length})',
    'artist': artist,
    'durationMs': 170000 + (i % 7) * 11000,
    'webUrl': 'https://audius.example/$prefix/$i',
  };
}

List<Map<String, Object?>> tracks(String prefix, int from, int count) => [
  for (var i = from; i < from + count; i++) track(prefix, i),
];

Map<String, Object?> playlistCard(int i) => {
  'kind': 'playlist',
  'id': 'pl-$i',
  'title': _playlists[i % _playlists.length],
  'subtitle': 'Spotify',
  'webUrl': 'https://audius.example/playlists/$i',
};

Map<String, Object?> artistCard(int i) => {
  'kind': 'artist',
  'id': 'art-$i',
  'title': _artists[i % _artists.length],
  'webUrl': 'https://audius.example/artists/$i',
};

/// Titles of the tracks of the shelf "New Music Videos" (the queue a tap on
/// one of its cards must play).
final shelfTrackIds = [for (var i = 0; i < 6; i++) 'mv-$i'];

/// `home`: two tabs ("Khám phá" and a playlist grid).
final homeTabsJson = jsonEncode([
  {'title': 'Khám phá', 'script': 'tab1'},
  {'title': 'Playlist', 'script': 'tab2'},
]);

/// `home` as one page: the source has no tab bar, so the Thể loại icon goes
/// in the root header.
final homeOnePageJson = jsonEncode({
  'sections': [
    {
      'title': 'Thịnh hành hôm nay',
      'layout': 'list',
      'items': tracks('h', 0, 8),
    },
  ],
});

/// Tab 1: a titled list of 8 tracks, a lazy list, a shelf of track cards,
/// a shelf of artists, a shelf of playlists and a list of playlist cards.
final khamPhaJson = jsonEncode({
  'sections': [
    {
      'title': 'Thịnh hành hôm nay',
      'layout': 'list',
      'items': tracks('t', 0, 8),
    },
    {
      'title': 'Mới phát hành',
      'layout': 'list',
      'script': 'more',
      'input': 'new',
    },
    {
      'title': 'New Music Videos',
      'layout': 'shelf',
      'items': tracks('mv', 0, 6),
    },
    {
      'title': 'Nghệ sĩ nổi bật',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 6; i++) artistCard(i)],
    },
    {
      'title': 'Playlist nổi bật',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 8; i++) playlistCard(i)],
    },
    {
      'title': 'Playlist cho bạn',
      'layout': 'list',
      'items': [for (var i = 0; i < 8; i++) playlistCard(i)],
    },
  ],
});

/// The cards of the lazy section of tab 1 (8, so it gets its `›`).
final lazyJson = jsonEncode({'items': tracks('n', 20, 8)});

/// Tab 2: a flat grid of playlists.
final playlistGridJson = jsonEncode({
  'items': [for (var i = 0; i < 8; i++) playlistCard(i)],
});

/// Playlist page [page] (0-based): 30 tracks, then 10 (the first page is longer than two viewports); `next` on the first.
String playlistJson(int page) => jsonEncode({
  if (page == 0)
    'info': {
      'title': 'Today’s Top Hits',
      'artists': [
        {'title': 'Spotify'},
      ],
      'webUrl': 'https://audius.example/playlists/0',
    },
  'tracks': page == 0 ? tracks('pl', 0, 30) : tracks('pl', 30, 10),
  'next': ?(page == 0 ? 'page-2' : null),
});

/// The artist page: a list section of 8 tracks (`›`), an album-less shelf.
final artistJson = jsonEncode({
  'info': {
    'title': 'The Weeknd',
    'subtitle': '12,3 triệu người nghe mỗi tháng',
  },
  'tracks': tracks('art', 0, 4),
  'sections': [
    {
      'title': 'Bài hát phổ biến',
      'layout': 'list',
      'items': tracks('pop', 0, 8),
    },
  ],
});

/// Fake streaming plugin: manifest script keys with their files.
const pgScripts = <String, Object?>{
  'music.home': 'home.js',
  'music.search': 'search.js',
  'music.stream': 'stream.js',
  'tab1': 'tab1.js',
  'tab2': 'tab2.js',
  'more': 'more.js',
  'music.playlist': 'playlist.js',
  'music.artist': 'artist.js',
  'music.genre': 'genre.js',
};
