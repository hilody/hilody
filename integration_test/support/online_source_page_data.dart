import 'dart:convert';

/// Everything the scripted source answers, as Dart constants: the Android
/// run cannot read `test/` files, so no page JSON lives outside this file.
/// Songs are popular English-language ones.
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
  'Peaceful Piano',
  'Throwback Thursday',
  'Hot Country',
  'Pop Rising',
];

Map<String, Object?> _track(String prefix, int i) {
  final (title, artist) = _songs[i % _songs.length];
  return {
    'kind': 'track',
    'id': '$prefix-$i',
    'title': i < _songs.length ? title : '$title (${i ~/ _songs.length})',
    'artist': artist,
    'durationMs': 170000 + (i % 7) * 11000,
  };
}

List<Map<String, Object?>> _tracks(String prefix, int from, int count) => [
  for (var i = from; i < from + count; i++) _track(prefix, i),
];

Map<String, Object?> _playlist(int i) => {
  'kind': 'playlist',
  'id': 'pl-$i',
  'title': _playlists[i % _playlists.length],
  'subtitle': 'Spotify · ${20 + i * 3} bài',
};

/// `home`: four tabs. Each `script` is a manifest key of the fake plugin.
final homeTabsJson = jsonEncode([
  {'title': 'Khám phá', 'script': 'tab1'},
  {'title': 'Bảng xếp hạng', 'script': 'tab2'},
  {'title': 'Playlist', 'script': 'tab3'},
  {'title': 'Podcast', 'script': 'tab4'},
]);

/// `home` with ten tabs of long English titles, all served by `tab1`.
final manyTabsJson = jsonEncode([
  for (final t in const [
    'Trending Worldwide',
    'Top Charts This Week',
    'New Releases Friday',
    'Editors’ Picks',
    'Chill and Relax Mix',
    'Workout Energy Boost',
    'Throwback Classics',
    'Indie Discoveries',
    'Podcasts and Talks',
    'Live Sessions Archive',
  ])
    {'title': t, 'script': 'tab1'},
]);

/// A source whose `home` is one page (no tab bar).
final homePageJson = jsonEncode({
  'sections': [
    {
      'title': 'Thịnh hành hôm nay',
      'layout': 'list',
      'items': _tracks('h', 0, 8),
    },
  ],
});

/// Tab 1: a list section, a shelf of playlists and one lazy section.
final sectionsTabJson = jsonEncode({
  'sections': [
    {
      'title': 'Thịnh hành hôm nay',
      'layout': 'list',
      'items': _tracks('t', 0, 8),
    },
    {
      'title': 'Playlist nổi bật',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 8; i++) _playlist(i)],
    },
    {
      'title': 'Mới phát hành',
      'layout': 'list',
      'script': 'more',
      'input': 'new',
    },
  ],
});

/// The cards of the lazy section.
final lazySectionJson = jsonEncode({'items': _tracks('n', 20, 6)});

/// Tab 2: a ranked flat list of 200 tracks, 100 per page; the first page
/// carries `next`.
String rankedPageJson(int page) => jsonEncode({
  'items': _tracks('r', page * 100, 100),
  'rank': true,
  'next': ?(page == 0 ? 'page-2' : null),
});

/// Tab 3: a flat grid of playlists.
final playlistsTabJson = jsonEncode({
  'items': [for (var i = 0; i < _playlists.length; i++) _playlist(i)],
});

/// A tab with nothing in it.
final emptyTabJson = jsonEncode({'items': <Object?>[]});

/// Fake streaming plugin: manifest script keys with their files.
const pageScripts = <String, Object?>{
  'music.home': 'home.js',
  'music.search': 'search.js',
  'music.stream': 'stream.js',
  'tab1': 'tab1.js',
  'tab2': 'tab2.js',
  'tab3': 'tab3.js',
  'tab4': 'tab4.js',
  'more': 'more.js',
};

/// The same plugin with no `home`: its root stays the search root.
const searchOnlyScripts = <String, Object?>{
  'music.search': 'search.js',
  'music.stream': 'stream.js',
};

/// Recent searches shown on the search-only root.
const recentSearches = [
  'Blinding Lights',
  'Shape of You',
  'Levitating',
  'Save Your Tears',
  'Starboy',
];
