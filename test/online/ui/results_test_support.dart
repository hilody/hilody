import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';

import 'online_ui_support.dart';

export 'fake_search.dart';

const resultsQuery = 'the weeknd';
const searchKey = (installId: sourceId, query: resultsQuery);
const resultsLocation = '/online/search/$sourceId/results?q=the%20weeknd';

/// Records what the page asks to play.
class FakePlay implements OnlinePlayAction {
  // The writer, requests and commands are never used by the page.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  final calls =
      <
        ({
          String installId,
          String source,
          List<OnlineCard> cards,
          int? tapped,
          OnlinePlayPage? page,
        })
      >[];
  OnlinePlayResult result = OnlinePlayResult.played;
  Map<String, TrackId> upserted = const {};

  @override
  Future<OnlinePlayResult> playFrom(
    String installId,
    String sourceName,
    List<OnlineCard> cards,
    int? tapped, {
    bool shuffle = false,
    OnlinePlayPage? page,
    void Function(Map<String, TrackId> idsByCard)? onUpserted,
    bool Function()? cancelled,
  }) async {
    calls.add((
      installId: installId,
      source: sourceName,
      cards: cards,
      tapped: tapped,
      page: page,
    ));
    onUpserted?.call(upserted);
    return result;
  }
}

OnlineCard song(
  String id,
  String title, {
  String artist = 'The Weeknd',
  Duration? duration = const Duration(minutes: 3, seconds: 20),
}) => OnlineCard(
  kind: OnlineCardKind.track,
  id: id,
  title: title,
  artist: artist,
  duration: duration,
);

const _titles = [
  'Blinding Lights',
  'Save Your Tears',
  'Starboy',
  'Shape of You',
  'Levitating',
];

/// [n] distinct tracks named after popular songs.
List<OnlineCard> songs(int n, {String prefix = 's'}) => [
  for (var i = 0; i < n; i++)
    song('$prefix$i', '${_titles[i % _titles.length]} $i'),
];

final topSong = song('top', 'Blinding Lights');
const albumCard = OnlineCard(
  kind: OnlineCardKind.album,
  id: 'al1',
  title: 'After Hours',
  artist: 'The Weeknd',
);
const playlistCard = OnlineCard(
  kind: OnlineCardKind.playlist,
  id: 'pl1',
  title: "Today's Top Hits",
);
const artistCard = OnlineCard(
  kind: OnlineCardKind.artist,
  id: 'ar1',
  title: 'Dua Lipa',
);

/// top, list, shelf: the order a plugin gives them.
SearchResults resultsOf({
  int rows = 3,
  String? next,
  PagingState paging = const PagingIdle(),
}) => SearchResults(
  sections: [
    PageSection(
      title: 'Top result',
      layout: SectionLayout.top,
      cards: [topSong],
    ),
    PageSection(
      title: 'Tracks',
      layout: SectionLayout.list,
      cards: songs(rows),
    ),
    PageSection(
      title: 'Playlists',
      layout: SectionLayout.shelf,
      cards: [playlistCard, albumCard, artistCard],
    ),
  ],
  pagingSection: 1,
  next: next,
  rowsLoaded: rows,
  paging: paging,
);

/// Overrides that put [play] behind the results page and keep the player
/// out of the test.
List<Override> resultsOverrides(FakePlay play) => [
  onlinePlayActionProvider.overrideWithValue(play),
  nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
];
