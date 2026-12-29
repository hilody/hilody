import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/contract/page_reader.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/results/result_kind.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/online/state/search/page_merge.dart';
import 'package:hilody/src/online/ui/results/result_chip.dart';

const _songs = ResultKind.songs;
const _albums = ResultKind.albums;
const _artists = ResultKind.artists;
const _playlists = ResultKind.playlists;

/// (title, layout, card kind, filter of `more`).
typedef _Part = (String, String, String, String?);

/// An unfiltered `search` answer in the shape a plugin's script builds it.
OnlinePage _answer(List<(String, String)> filters, List<_Part> parts) {
  var n = 0;
  return readSearchOutput(
    jsonEncode({
      'filters': [
        for (final (title, input) in filters) {'title': title, 'input': input},
      ],
      'sections': [
        for (final (title, layout, kind, more) in parts)
          {
            'title': title,
            'layout': layout,
            'items': [
              for (var i = 0; i < 2; i++)
                {'kind': kind, 'id': 'c${n++}', 'title': 'Blinding Lights'},
            ],
            if (more != null) 'more': {'filter': more},
          },
      ],
    }),
  ).page;
}

typedef _Case = ({
  List<(String, String)> filters,
  List<_Part> parts,
  Map<ResultKind, String> kinds,
  List<ResultKind> chips,
  List<String> own,
});

// The sections and filters of `src/streaming/<slug>/src/search.js`.
const _published = <String, _Case>{
  'youtube': (
    filters: [
      ('Songs & Videos', 'videos'),
      ('Playlists', 'playlists'),
      ('Channels', 'channels'),
    ],
    parts: [
      ('Top Result', 'top', 'track', null),
      ('Songs & Videos', 'list', 'track', 'videos'),
      ('Playlists', 'shelf', 'playlist', 'playlists'),
      ('Channels', 'shelf', 'artist', 'channels'),
    ],
    kinds: {_songs: 'videos', _playlists: 'playlists', _artists: 'channels'},
    chips: [_songs, _artists, _playlists],
    own: [],
  ),
  'youtube-music': (
    filters: [
      ('Songs', 'songs'),
      ('Videos', 'videos'),
      ('Albums', 'albums'),
      ('Artists', 'artists'),
      ('Playlists', 'playlists'),
    ],
    parts: [
      ('Top Result', 'top', 'artist', null),
      ('Songs', 'list', 'track', 'songs'),
      ('Videos', 'list', 'track', 'videos'),
      ('Albums', 'shelf', 'album', 'albums'),
      ('Artists', 'shelf', 'artist', 'artists'),
      ('Playlists', 'shelf', 'playlist', 'playlists'),
    ],
    kinds: {
      _songs: 'songs',
      _albums: 'albums',
      _artists: 'artists',
      _playlists: 'playlists',
    },
    chips: [_songs, _albums, _artists, _playlists],
    // The second filter of the songs stays a chip of its own.
    own: ['videos'],
  ),
  'jamendo': (
    filters: [('Rock', 'rock'), ('Pop', 'pop'), ('Jazz', 'jazz')],
    parts: [('Tracks', 'list', 'track', null)],
    kinds: {},
    chips: [_songs],
    own: ['rock', 'pop', 'jazz'],
  ),
  'archive-source': (
    filters: [
      ('Live Concerts (etree)', 'etree'),
      ('78 RPM Records', '78rpm'),
      ('Audiobooks', 'audio_bookspoetry'),
    ],
    parts: [('Audio Recordings', 'list', 'track', null)],
    kinds: {},
    chips: [_songs],
    own: ['etree', '78rpm', 'audio_bookspoetry'],
  ),
};

// Cut down from the answers the scripts of these plugins gave on 29/12/2026:
// filters, section titles, layouts, card kinds and `more`.
const _captured = <String, _Case>{
  'audius': (
    filters: [
      ('Tracks', 'tracks'),
      ('Playlists', 'playlists'),
      ('Artists', 'users'),
    ],
    parts: [
      ('Top Result', 'top', 'track', null),
      ('Top Tracks', 'list', 'track', 'tracks'),
      ('Playlists', 'list', 'playlist', 'playlists'),
      ('Artists', 'shelf', 'artist', 'users'),
    ],
    kinds: {_songs: 'tracks', _playlists: 'playlists', _artists: 'users'},
    chips: [_songs, _artists, _playlists],
    own: [],
  ),
  'soundcloud': (
    filters: [
      ('Tracks', 'tracks'),
      ('Playlists & Albums', 'playlists'),
      ('Artists', 'users'),
    ],
    parts: [
      ('Top Result', 'top', 'track', null),
      ('Top Tracks', 'list', 'track', 'tracks'),
      ('Playlists & Albums', 'list', 'playlist', 'playlists'),
      ('Artists', 'shelf', 'artist', 'users'),
    ],
    kinds: {_songs: 'tracks', _playlists: 'playlists', _artists: 'users'},
    chips: [_songs, _artists, _playlists],
    own: [],
  ),
  'zingmp3-source': (
    filters: [
      ('Bài hát', 'songs'),
      ('Playlist & Album', 'playlists'),
      ('Nghệ sĩ', 'artists'),
    ],
    parts: [
      ('Kết quả hàng đầu', 'top', 'track', null),
      ('Bài hát', 'list', 'track', 'songs'),
      ('Playlist & Album', 'list', 'playlist', 'playlists'),
      ('Nghệ sĩ', 'shelf', 'artist', 'artists'),
    ],
    kinds: {_songs: 'songs', _playlists: 'playlists', _artists: 'artists'},
    chips: [_songs, _artists, _playlists],
    own: [],
  ),
  'bilibili': (
    filters: [('Videos & Music', 'videos'), ('Creators / Artists', 'users')],
    parts: [
      ('Top Result', 'top', 'track', null),
      ('Videos & Songs', 'list', 'track', 'videos'),
      ('Creators / Artists', 'shelf', 'artist', 'users'),
    ],
    kinds: {_songs: 'videos', _artists: 'users'},
    chips: [_songs, _artists],
    own: [],
  ),
  'bandcamp-source': (
    filters: [
      ('Tracks', 'track'),
      ('Albums', 'album'),
      ('Artists / Labels', 'artist'),
    ],
    parts: [
      ('Tracks', 'list', 'track', 'track'),
      ('Albums', 'list', 'album', 'album'),
      ('Artists / Labels', 'shelf', 'artist', 'artist'),
    ],
    kinds: {_songs: 'track', _albums: 'album', _artists: 'artist'},
    chips: [_songs, _albums, _artists],
    own: [],
  ),
  'podcasts': (
    filters: [('Shows', 'shows'), ('Episodes', 'episodes')],
    parts: [
      ('Shows', 'shelf', 'album', 'shows'),
      ('Episodes', 'list', 'track', 'episodes'),
    ],
    kinds: {_albums: 'shows', _songs: 'episodes'},
    chips: [_songs, _albums],
    own: [],
  ),
};

void main() {
  for (final MapEntry(key: slug, value: c) in {
    ..._published,
    ..._captured,
  }.entries) {
    test('$slug: its filters by kind and its chips', () {
      final page = _answer(c.filters, c.parts);
      expect(kindFilters(page), c.kinds);
      final chips = resultChips(firstResults(page));
      expect(chips, [
        for (final kind in c.chips) (kind: kind, input: null),
        for (final input in c.own) (kind: null, input: input),
      ]);
    });
  }

  test('a section of mixed kinds or an undeclared filter names no kind', () {
    OnlinePage page(String more, List<String> kinds) => readSearchOutput(
      jsonEncode({
        'filters': [
          {'title': 'Albums', 'input': 'albums'},
        ],
        'sections': [
          {
            'items': [
              for (final (i, kind) in kinds.indexed)
                {'kind': kind, 'id': '$i', 'title': 'Starboy'},
            ],
            'more': {'filter': more},
          },
        ],
      }),
    ).page;
    expect(kindFilters(page('albums', ['album'])), {_albums: 'albums'});
    expect(kindFilters(page('albums', ['album', 'track'])), isEmpty);
    expect(kindFilters(page('other', ['album'])), isEmpty);
  });

  /// Filters as (input, declared kind); one part of [cards] naming [more].
  OnlinePage declared(
    List<(String, String?)> filters, {
    String cards = 'track',
    String? more,
  }) => readSearchOutput(
    jsonEncode({
      'filters': [
        for (final (input, kind) in filters)
          {'title': input, 'input': input, 'kind': ?kind},
      ],
      'sections': [
        {
          'items': [
            {'kind': cards, 'id': '1', 'title': 'Starboy'},
          ],
          if (more != null) 'more': {'filter': more},
        },
      ],
    }),
  ).page;

  test('a declared kind needs no part, and gets its chip without cards', () {
    final page = declared([('p', 'playlist'), ('u', 'artist')]);
    expect(kindFilters(page), {_playlists: 'p', _artists: 'u'});
    expect(resultChips(firstResults(page)), [
      (kind: _songs, input: null),
      (kind: _artists, input: null),
      (kind: _playlists, input: null),
    ]);
  });

  test('the first filter of a declared kind wins', () {
    final page = declared([('songs', 'track'), ('videos', 'track')]);
    expect(kindFilters(page), {_songs: 'songs'});
    expect(resultChips(firstResults(page)).last, (kind: null, input: 'videos'));
  });

  test('a declared kind beats the filter a part names', () {
    final page = declared(
      [('old', null), ('new', 'album')],
      cards: 'album',
      more: 'old',
    );
    expect(kindFilters(page), {_albums: 'new'});
  });

  test('a filter declared as one kind is not read as another', () {
    // The second filter of a kind holds no kind yet: still not the albums'.
    final page = declared(
      [('songs', 'track'), ('videos', 'track')],
      cards: 'album',
      more: 'videos',
    );
    expect(kindFilters(page), {_songs: 'songs'});
  });

  test('an unknown kind leaves the filter a chip of its own', () {
    final page = declared([('r', 'radio')]);
    expect(kindFilters(page), isEmpty);
    expect(resultChips(firstResults(page)).last, (kind: null, input: 'r'));
  });

  test('a later page keeps the filters read from the first', () {
    final first = firstResults(
      OnlinePage(
        filters: const [PageFilter(title: 'Songs', input: 'songs')],
        sections: _answer(
          [('Songs', 'songs')],
          [('Songs', 'list', 'track', 'songs')],
        ).sections,
        next: 'n1',
      ),
    );
    final next = mergePage(first, _answer([], [('', 'list', 'album', null)]));
    expect(next.kindFilters, {_songs: 'songs'});
    expect(next.withPaging(const PagingLoading()).kindFilters, {
      _songs: 'songs',
    });
  });
}
