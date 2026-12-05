import 'dart:convert';

import 'online_playlist_genre_data.dart';

/// `genre` as a list: two groups with colours.
final genreListJson = jsonEncode([
  {
    'title': 'Pop',
    'input': 'pop',
    'group': 'Thể loại chính',
    'color': '#E91E63',
  },
  {
    'title': 'Chill',
    'input': 'chill',
    'group': 'Thể loại chính',
    'color': '#2196F3',
  },
  {
    'title': 'Jazz',
    'input': 'jazz',
    'group': 'Thể loại chính',
    'color': '#FF9800',
  },
  {
    'title': 'Workout',
    'input': 'workout',
    'group': 'Tâm trạng',
    'color': '#4CAF50',
  },
  {'title': 'Offline', 'input': 'offline', 'group': 'Tâm trạng'},
  {'title': 'Broken', 'input': 'bad', 'group': 'Tâm trạng'},
]);

/// A genre page [page] that is one flat list (`pop`): 30 then 10 tracks (a first page longer than two viewports, or the near-end listener pages on by itself).
String genreFlatJson(int page) => jsonEncode({
  'items': page == 0 ? tracks('g', 0, 30) : tracks('g', 30, 10),
  'next': ?(page == 0 ? 'p2' : null),
});

/// A genre page of several sections (`chill`).
final genreMultiJson = jsonEncode({
  'sections': [
    {'title': 'Bài hát', 'layout': 'list', 'items': tracks('gm', 0, 8)},
    {
      'title': 'Playlist',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 6; i++) playlistCard(i)],
    },
    {
      'title': 'Nghệ sĩ',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 6; i++) artistCard(i)],
    },
  ],
});

/// A genre page with nothing in it (`jazz`).
final genreEmptyJson = jsonEncode({'items': <Object?>[]});
