import 'dart:convert';

/// Everything the scripted source answers on the album and artist pages, as
/// Dart constants: the Android run cannot read `test/` files. Songs are
/// popular English-language ones.
const _albumTracks = <(String, int)>[
  ('Alone Again', 250),
  ('Too Late', 239),
  ('Hardest To Love', 211),
  ('Scared To Live', 191),
  ('Snowchild', 247),
  ('Escape From LA', 355),
  ('Heartless', 198),
  ('Faith', 283),
  ('Blinding Lights', 200),
  ('In Your Eyes', 237),
  ('Save Your Tears', 215),
  ('Repeat After Me (Interlude)', 195),
  ('After Hours', 361),
  ('Until I Bleed Out', 190),
];

/// Album card of the artist's other albums and of the source page shelf.
Map<String, Object?> albumCard(int i) => {
  'kind': 'album',
  'id': 'alb-$i',
  'title': const ['After Hours', 'Dawn FM', 'Starboy', 'Beauty Behind'][i % 4],
  'webUrl': 'https://audius.example/the-weeknd/albums/$i',
  'subtitle': const [
    'The Weeknd · 2020',
    'The Weeknd · 2022',
    'The Weeknd · 2016',
    'The Weeknd · 2014',
  ][i % 4],
};

Map<String, Object?> artistCard(int i) => {
  'kind': 'artist',
  'id': 'art-$i',
  'webUrl': 'https://audius.example/artists/$i',
  'title': const [
    'The Weeknd',
    'Ed Sheeran',
    'Dua Lipa',
    'Harry Styles',
  ][i % 4],
  'subtitle': 'Nghệ sĩ',
};

Map<String, Object?> playlistCard(int i) => {
  'kind': 'playlist',
  'id': 'pl-$i',
  'title': const ['Today’s Top Hits', 'RapCaviar', 'Chill Hits'][i % 3],
  'subtitle': 'Spotify · ${20 + i * 3} bài',
};

/// Track [i] of a list named [prefix]; a number past the album's tracks
/// repeats the titles with a counter.
Map<String, Object?> track(String prefix, int i, {bool plays = false}) {
  final (title, seconds) = _albumTracks[i % _albumTracks.length];
  return {
    'kind': 'track',
    'id': '$prefix-$i',
    'title': i < _albumTracks.length
        ? title
        : '$title (${i ~/ _albumTracks.length})',
    'artist': 'The Weeknd',
    'durationMs': seconds * 1000,
    'webUrl': 'https://audius.example/the-weeknd/$prefix-$i',
    'hasLyrics': i % 3 == 0,
    'albums': [
      {'id': 'alb-0', 'title': 'After Hours'},
    ],
    'artists': [
      {'id': 'art-0', 'title': 'The Weeknd'},
    ],
    if (plays) 'plays': 2400000000 ~/ (i + 1),
  };
}

List<Map<String, Object?>> tracks(
  String prefix,
  int from,
  int count, {
  bool plays = false,
}) => [
  for (var i = from; i < from + count; i++) track(prefix, i, plays: plays),
];

/// The album page: one page of 14 tracks, the artist as a chip.
final albumJson = jsonEncode({
  'info': {
    'title': 'After Hours',
    'artists': [
      {'id': 'art-0', 'title': 'The Weeknd'},
    ],
    'year': 2020,
    'trackCount': 14,
    'webUrl': 'https://audius.example/the-weeknd/after-hours',
  },
  'tracks': tracks('alb', 0, 14),
  'sections': [
    {
      'title': 'Album khác của The Weeknd',
      'layout': 'shelf',
      'items': [for (var i = 1; i < 4; i++) albumCard(i)],
    },
  ],
});

/// The artist page: top songs with plays, then shelves.
final artistJson = jsonEncode({
  'info': {
    'title': 'The Weeknd',
    'subtitle': '12,3 triệu người nghe mỗi tháng',
    'description':
        'Ca sĩ và nhạc sĩ người Canada. Bài mới nhất phát hành tháng 10/2026.',
    'webUrl': 'https://audius.example/the-weeknd',
  },
  'tracks': tracks('art', 0, 8, plays: true),
  'sections': [
    {
      'title': 'Album',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 3; i++) albumCard(i)],
    },
    {
      'title': 'Playlist',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 3; i++) playlistCard(i)],
    },
    {
      'title': 'Fan cũng nghe',
      'layout': 'shelf',
      'items': [for (var i = 1; i < 4; i++) artistCard(i)],
    },
  ],
});

/// A page with a title and nothing else.
final emptyDetailJson = jsonEncode({
  'info': {'title': 'After Hours'},
});

/// Page [page] (0-based) of a long album: 100 tracks a page, [pages] pages,
/// `next` on every page but the last. [total] is the header's `trackCount`
/// (null: the plugin gives none).
String pagedAlbumJson(int page, {required int pages, int? total}) =>
    jsonEncode({
      if (page == 0)
        'info': {
          'title': 'Greatest Hits Live',
          'artists': [
            {'id': 'art-0', 'title': 'The Weeknd'},
          ],
          'trackCount': ?total,
        },
      'tracks': tracks('pg', page * 100, 100),
      'next': ?(page + 1 < pages ? 'page-${page + 2}' : null),
    });

/// The radio's related tracks.
final relatedJson = jsonEncode({
  'sections': [
    {
      'title': 'Giống bài này',
      'layout': 'list',
      'items': tracks('rel', 20, 12),
    },
  ],
});

/// The source page: a shelf of albums and one of artists to open pages from.
final homeJson = jsonEncode({
  'sections': [
    {
      'title': 'Album mới',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 4; i++) albumCard(i)],
    },
    {
      'title': 'Nghệ sĩ nổi bật',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 4; i++) artistCard(i)],
    },
    {'title': 'Thịnh hành', 'layout': 'list', 'items': tracks('h', 0, 6)},
  ],
});

/// Fake streaming plugin: manifest script keys with their files.
const detailScripts = <String, Object?>{
  'music.home': 'home.js',
  'music.search': 'search.js',
  'music.stream': 'stream.js',
  'music.album': 'album.js',
  'music.artist': 'artist.js',
  'music.related': 'related.js',
};
