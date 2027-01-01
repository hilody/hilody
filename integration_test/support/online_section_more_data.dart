import 'dart:async';
import 'dart:convert';

import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../test/online/ui/online_ui_support.dart' show sourceId;
import 'online_playlist_genre_data.dart';
import 'online_playlist_genre_fixture.dart';

/// Manifest keys of the scripted plugin: the default fake plugin's plus the
/// three `more` scripts a section can point at.
const smScripts = <String, Object?>{
  ...pgScripts,
  'moretracks': 'moretracks.js',
  'moreplaylists': 'moreplaylists.js',
  'morealbums': 'morealbums.js',
};

Map<String, Object?> _more(String script, String input) => {
  'script': script,
  'input': input,
};

Map<String, Object?> album(int i) => {
  'kind': 'album',
  'id': 'alb-$i',
  'title': const [
    '÷ (Divide)',
    '× (Multiply)',
    '+ (Plus)',
    '= (Equals)',
  ][i % 4],
  'subtitle': 'Ed Sheeran · ${2011 + i % 11}',
  'webUrl': 'https://audius.example/albums/$i',
};

/// Tab 1: a track list with `more` and 3 rows, a track shelf with `more`, a
/// playlist shelf with `more`, a playlist shelf without it and a list of 3
/// rows without it.
final smTabJson = jsonEncode({
  'sections': [
    {
      'title': 'Top Songs',
      'layout': 'list',
      'items': tracks('top', 0, 3),
      'more': _more('moretracks', 'top'),
    },
    {
      'title': 'Hot Tracks',
      'layout': 'shelf',
      'items': tracks('hot', 0, 6),
      'more': _more('moretracks', 'hot'),
    },
    {
      'title': 'Featured Playlists',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 8; i++) playlistCard(i)],
      'more': _more('moreplaylists', 'pl'),
    },
    {
      'title': 'Playlists For You',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 8; i++) playlistCard(i)],
    },
    {'title': 'Quick Picks', 'layout': 'list', 'items': tracks('qp', 0, 3)},
  ],
});

/// The artist page: a Top Songs list and an Albums shelf, both with `more`.
final smArtistJson = jsonEncode({
  'info': {'title': 'Ed Sheeran', 'subtitle': '98 million monthly listeners'},
  'tracks': tracks('art', 0, 4),
  'sections': [
    {
      'title': 'Top Songs',
      'layout': 'list',
      'items': tracks('as', 0, 5),
      'more': _more('moretracks', 'artist-top'),
    },
    {
      'title': 'Albums',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 6; i++) album(i)],
      'more': _more('morealbums', 'albums'),
    },
  ],
});

/// Search answer: a list and a shelf that have their own chip, and a shelf
/// that has none.
final smSearchJson = jsonEncode({
  'filters': [
    {'title': 'Songs & Videos', 'input': 'videos'},
    {'title': 'Artist profiles', 'input': 'artists'},
  ],
  'sections': [
    {
      'title': 'Songs',
      'layout': 'list',
      'items': tracks('s', 0, 8),
      'more': {'filter': 'videos'},
    },
    {
      'title': 'Artists',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 6; i++) artistCard(i)],
      'more': {'filter': 'artists'},
    },
    {
      'title': 'Playlists',
      'layout': 'shelf',
      'items': [for (var i = 0; i < 8; i++) playlistCard(i)],
    },
  ],
});

String _page(List<Map<String, Object?>> items, String? next) =>
    jsonEncode({'items': items, 'next': ?next});

RunScriptError _error(RunErrorKind kind) => RunScriptError(
  kind,
  'scripted',
  fetchFailure: kind == RunErrorKind.network
      ? const FetchFailureInfo(kind: FetchFailureKind.network)
      : null,
);

Future<RunOutcome> _after(RunOutcome o) =>
    Future<RunOutcome>.delayed(const Duration(milliseconds: 60), () => o);

/// A plugin whose sections carry `more`. The `more` scripts answer by their
/// input:
/// - `top` 25 + 8 tracks over two pages, `artist-top` 25 + 6 (page 1 must fill more than a desktop viewport, else page 2 loads at once), `hot` 10;
/// - `nextfail` a first page, then the next page finds no network;
/// - `held` / `heldgrid` wait on [hold] (the skeleton stays);
/// - `busy`, `offline`, `empty`: the first read fails or is empty;
/// - `pl` 12 + 6 playlists, `albums` 12 + 6 albums (grids).
class SmScript extends PgScript {
  SmScript() : super(PgVariant.normal, wire: false) {
    runner
      ..on(sourceId, 'music.home', (_, _) => _after(RunOk(homeTabsJson)))
      ..on(sourceId, 'tab1', (_, _) => _after(RunOk(smTabJson)))
      ..on(sourceId, 'tab2', (_, _) => _after(RunOk(playlistGridJson)))
      ..on(sourceId, 'music.artist', (_, _) => _after(RunOk(smArtistJson)))
      ..on(sourceId, 'music.search', (req, _) {
        final filter = (req.input as Map?)?['filter'] as String?;
        if (filter != null) searchFilters.add(filter);
        return _after(RunOk(smSearchJson));
      })
      ..on(sourceId, 'moretracks', (req, _) => _tracks(req.input))
      ..on(
        sourceId,
        'moreplaylists',
        (req, _) => _cards(req.input, playlistCard),
      )
      ..on(sourceId, 'morealbums', (req, _) => _cards(req.input, album));
  }

  /// Completed by a self-check step to let the `held` inputs answer.
  Completer<void>? hold;

  /// Filters the search script was asked for.
  final searchFilters = <String>[];

  Future<RunOutcome> _tracks(Object? raw) async {
    final map = (raw as Map?) ?? const {};
    final input = map['input'] as String?;
    final next = map['next'] as String?;
    switch (input) {
      case 'held':
        await hold?.future;
        return _after(RunOk(_page(tracks('h', 0, 12), null)));
      case 'busy':
        return _after(const RunBusy());
      case 'offline':
        return _after(_error(RunErrorKind.network));
      case 'empty':
        return _after(RunOk(_page(const [], null)));
      case 'nextfail':
        return next == null
            ? _after(RunOk(_page(tracks('nf', 0, 20), 'p2')))
            : _after(_error(RunErrorKind.network));
      case 'artist-top':
        return _after(
          RunOk(
            next == null
                ? _page(tracks('at', 0, 25), 'p2')
                : _page(tracks('at', 25, 6), null),
          ),
        );
      case 'hot':
        return _after(RunOk(_page(tracks('ht', 0, 10), null)));
      default:
        return _after(
          RunOk(
            next == null
                ? _page(tracks('tp', 0, 25), 'p2')
                : _page(tracks('tp', 25, 8), null),
          ),
        );
    }
  }

  Future<RunOutcome> _cards(
    Object? raw,
    Map<String, Object?> Function(int) card,
  ) async {
    final map = (raw as Map?) ?? const {};
    final next = map['next'] as String?;
    if (map['input'] == 'heldgrid') await hold?.future;
    final from = next == null ? 0 : 12;
    final count = next == null ? 12 : 6;
    return _after(
      RunOk(
        _page([
          for (var i = from; i < from + count; i++) card(i),
        ], next == null ? 'p2' : null),
      ),
    );
  }
}
