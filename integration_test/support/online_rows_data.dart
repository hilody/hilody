import 'dart:convert';

/// Everything the scripted source answers in the online rows self-check, as
/// Dart constants (the Android run cannot read `test/` files). Songs, albums,
/// playlists and artists are popular English-language ones.
///
/// The cards are chosen to hit every line rule of the online tables of
/// `mockups/screens/00-row-lines.md`: an artist as `artist`, as `artists`
/// only and missing; a subtitle on its own and beside an artist; an album
/// name; neither.
const rowsSource = 'Audius';

const rowsHits = <(String, String)>[
  ('Blinding Lights', 'The Weeknd'),
  ('Shape of You', 'Ed Sheeran'),
  ('Levitating', 'Dua Lipa'),
  ('Save Your Tears', 'The Weeknd'),
  ('As It Was', 'Harry Styles'),
  ('bad guy', 'Billie Eilish'),
  ('Watermelon Sugar', 'Harry Styles'),
  ('Someone You Loved', 'Lewis Capaldi'),
  ('Dance Monkey', 'Tones and I'),
  ('Perfect', 'Ed Sheeran'),
  ('Circles', 'Post Malone'),
  ('Stay', 'The Kid LAROI'),
  ('Starboy', 'The Weeknd'),
  ('Peaches', 'Justin Bieber'),
  ('drivers license', 'Olivia Rodrigo'),
];

const rowsAlbumTracks = <String>[
  'Alone Again',
  'Too Late',
  'Hardest To Love',
  'Scared To Live',
  'Snowchild',
  'Escape From LA',
  'Heartless',
  'Faith',
  'Blinding Lights',
  'In Your Eyes',
  'Save Your Tears',
  'Repeat After Me (Interlude)',
  'After Hours',
  'Until I Bleed Out',
];

/// A track card as the plugin sends it.
Map<String, Object?> rowsTrack(
  String id,
  String title, {
  String? artist,
  List<String> artists = const [],
  String? subtitle,
  String? album,
  int? seconds = 200,
  int? plays,
  bool lyrics = false,
}) => {
  'kind': 'track',
  'id': id,
  'title': title,
  'artist': ?artist,
  if (artists.isNotEmpty)
    'artists': [
      for (final a in artists) {'id': 'a-$a', 'title': a},
    ],
  'subtitle': ?subtitle,
  if (album != null)
    'albums': [
      {'id': 'alb-0', 'title': album},
    ],
  if (seconds != null) 'durationMs': seconds * 1000,
  'plays': ?plays,
  if (lyrics) 'hasLyrics': true,
  'webUrl': 'https://audius.example/rows/$id',
};

/// An album, playlist or artist card.
Map<String, Object?> rowsCard(
  String kind,
  String id,
  String title, {
  String? artist,
  String? subtitle,
}) => {
  'kind': kind,
  'id': id,
  'title': title,
  'artist': ?artist,
  'subtitle': ?subtitle,
  'webUrl': 'https://audius.example/rows/$id',
};

Map<String, Object?> _hit(String prefix, int i) {
  final (title, artist) = rowsHits[i % rowsHits.length];
  return rowsTrack('$prefix-$i', title, artist: artist, seconds: 170 + i * 7);
}

/// `home`: three tabs. Each `script` is a manifest key of the fake plugin.
final rowsHomeJson = jsonEncode([
  {'title': 'Khám phá', 'script': 'tab1'},
  {'title': 'Xếp hạng', 'script': 'tab2'},
  {'title': 'Top 15', 'script': 'tab3'},
]);

/// Tab 1: a shelf of albums, of songs, of playlists, of artists and a mixed
/// shelf. The first card of each kind has the richest lines.
final rowsShelvesJson = jsonEncode({
  'sections': [
    {
      'title': 'Album mới',
      'layout': 'shelf',
      'items': [
        rowsCard('album', 'alb-1', 'After Hours', artist: 'The Weeknd'),
        rowsCard('album', 'alb-2', 'Dawn FM', subtitle: '2022 · 16 bài'),
        rowsCard('album', 'alb-3', 'Starboy'),
      ],
    },
    {
      'title': 'Bài hát mới',
      'layout': 'shelf',
      'items': [
        rowsTrack(
          'sh-0',
          'Blinding Lights',
          artist: 'The Weeknd',
          album: 'After Hours',
        ),
        rowsTrack(
          'sh-1',
          'Perfect Duet',
          artists: ['Ed Sheeran', 'Beyoncé'],
          album: 'Divide',
          seconds: 259,
        ),
        rowsTrack('sh-2', 'Levitating', seconds: 203),
        rowsTrack('sh-3', 'Shape of You', artist: 'Ed Sheeran', seconds: null),
      ],
    },
    {
      'title': 'Playlist nổi bật',
      'layout': 'shelf',
      'items': [
        rowsCard('playlist', 'pl-1', 'Today’s Top Hits', subtitle: '50 bài'),
        rowsCard(
          'playlist',
          'pl-2',
          'RapCaviar',
          artist: 'Spotify',
          subtitle: '50 bài',
        ),
        rowsCard('playlist', 'pl-3', 'Chill Hits'),
      ],
    },
    {
      'title': 'Nghệ sĩ nổi bật',
      'layout': 'shelf',
      'items': [
        rowsCard('artist', 'art-1', 'The Weeknd', subtitle: '12,3 Tr nghe'),
        rowsCard('artist', 'art-2', 'Dua Lipa'),
        rowsCard('artist', 'art-3', 'Harry Styles', subtitle: '9 Tr nghe'),
      ],
    },
    {
      'title': 'Dành cho bạn',
      'layout': 'shelf',
      'items': [
        rowsTrack(
          'mx-0',
          'Save Your Tears',
          artist: 'The Weeknd',
          album: 'After Hours',
        ),
        rowsCard('album', 'mx-1', 'Midnights', artist: 'Taylor Swift'),
        rowsCard('playlist', 'mx-2', 'Pop Rising', subtitle: '30 bài'),
        rowsCard('artist', 'mx-3', 'Billie Eilish'),
      ],
    },
  ],
});

/// Tab 2: a ranked flat list of 12 cards, tracks except the album at rank 4.
final rowsRankedMixedJson = jsonEncode({
  'items': [
    for (var i = 0; i < 12; i++)
      if (i == 3)
        rowsCard('album', 'rk-alb', 'After Hours', artist: 'The Weeknd')
      else
        _hit('rk', i),
  ],
  'rank': true,
});

/// Tab 3: a ranked flat list of 15 tracks.
final rowsRankedJson = jsonEncode({
  'items': [for (var i = 0; i < 15; i++) _hit('top', i)],
  'rank': true,
});

/// Fake streaming plugin: manifest script keys with their files.
const rowsScripts = <String, Object?>{
  'music.home': 'home.js',
  'music.search': 'search.js',
  'music.stream': 'stream.js',
  'tab1': 'tab1.js',
  'tab2': 'tab2.js',
  'tab3': 'tab3.js',
  'music.album': 'album.js',
  'music.playlist': 'playlist.js',
  'music.artist': 'artist.js',
};
