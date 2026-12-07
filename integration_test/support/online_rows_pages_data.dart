import 'dart:convert';

import 'online_rows_data.dart';

/// The pages the scripted source answers for an album, a playlist and an
/// artist (see `online_rows_data.dart`).
/// The album page. Track 0 has lyrics, track 1 only `artists`, track 2 a
/// subtitle, track 3 no artist at all.
final rowsAlbumJson = jsonEncode({
  'info': {
    'title': 'After Hours',
    'artists': [
      {'id': 'art-0', 'title': 'The Weeknd'},
    ],
    'year': 2020,
    'trackCount': rowsAlbumTracks.length,
    'webUrl': 'https://audius.example/rows/after-hours',
  },
  'tracks': [
    for (var i = 0; i < rowsAlbumTracks.length; i++)
      switch (i) {
        1 => rowsTrack(
          'alb-$i',
          rowsAlbumTracks[i],
          artists: ['The Weeknd', 'Doja Cat'],
          album: 'After Hours',
          lyrics: true,
        ),
        2 => rowsTrack(
          'alb-$i',
          rowsAlbumTracks[i],
          artist: 'The Weeknd',
          subtitle: 'Bản live',
          album: 'After Hours',
        ),
        3 => rowsTrack('alb-$i', rowsAlbumTracks[i], album: 'After Hours'),
        _ => rowsTrack(
          'alb-$i',
          rowsAlbumTracks[i],
          artist: 'The Weeknd',
          album: 'After Hours',
          lyrics: i % 3 == 0,
        ),
      },
  ],
});

/// The playlist page: 12 tracks; track 0 has an album, track 1 none, track 2
/// a subtitle.
final rowsPlaylistJson = jsonEncode({
  'info': {
    'title': 'Today’s Top Hits',
    'artists': [
      {'title': 'Spotify'},
    ],
    'webUrl': 'https://audius.example/rows/top-hits',
  },
  'tracks': [
    for (var i = 0; i < 12; i++)
      rowsTrack(
        'pl-$i',
        rowsHits[i].$1,
        artist: rowsHits[i].$2,
        album: i == 0 ? 'After Hours' : null,
        subtitle: i == 2 ? 'Remix' : null,
      ),
  ],
});

/// The artist page: top songs (play counts on tracks 0 and 1, an album on
/// track 2, a subtitle on track 3) and a shelf of albums.
final rowsArtistJson = jsonEncode({
  'info': {
    'title': 'The Weeknd',
    'subtitle': '12,3 triệu người nghe mỗi tháng',
    'webUrl': 'https://audius.example/rows/the-weeknd',
  },
  'tracks': [
    for (var i = 0; i < 6; i++)
      rowsTrack(
        'ar-$i',
        rowsHits[i * 2].$1,
        artist: 'The Weeknd',
        plays: i < 2 ? 2400000000 ~/ (i + 1) : null,
        album: i == 2 ? 'Starboy' : null,
        subtitle: i == 3 ? 'Single' : null,
      ),
  ],
  'sections': [
    {
      'title': 'Album',
      'layout': 'shelf',
      'items': [
        rowsCard('album', 'ar-alb-1', 'After Hours', artist: 'The Weeknd'),
        rowsCard('album', 'ar-alb-2', 'Dawn FM', artist: 'The Weeknd'),
      ],
    },
  ],
});
