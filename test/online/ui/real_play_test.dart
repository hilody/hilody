import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/browse/play_actions.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/data/tracks/online_track_writer.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/playback/domain/playback_commands.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';

import 'online_ui_support.dart';
import 'results_test_support.dart';

/// Writes nothing; answers after a real delay, so the page has frames to
/// drop anything that is not kept alive.
class _FakeWriter implements OnlineTrackWriter {
  @override
  Future<List<TrackId>> upsertCards(
    String installId,
    List<OnlineCard> cards,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return [for (var i = 0; i < cards.length; i++) TrackId(i + 1)];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Commands implements PlaybackCommands {
  final plays = <({List<TrackId> ids, int start})>[];

  @override
  Future<void> playTracks(
    List<TrackId> tracks, {
    int startIndex = 0,
    bool shuffle = false,
    required PlayContext context,
  }) async => plays.add((ids: tracks, start: startIndex));

  @override
  Future<void> playNext(List<TrackId> tracks) async {}

  @override
  Future<void> enqueue(List<TrackId> tracks) async {}
}

/// The page with the real [OnlinePlayAction] over a fake writer and player.
Future<_Commands> _open(WidgetTester tester, SearchResults view) async {
  final commands = _Commands();
  await pumpOnline(
    tester,
    location: resultsLocation,
    search: FakeSearch(view, searchKey),
    overrides: [
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      onlinePlayActionProvider.overrideWith(
        (ref) => OnlinePlayAction(
          writer: _FakeWriter(),
          requests: ref.read(playRequestsProvider.notifier),
          commands: commands,
        ),
      ),
    ],
  );
  return commands;
}

void main() {
  testWidgets('a top-only page: Phát reaches the player', (tester) async {
    final commands = await _open(
      tester,
      SearchResults(
        sections: [
          PageSection(
            title: 'Top result',
            layout: SectionLayout.top,
            cards: [topSong],
          ),
        ],
        rowsLoaded: 0,
      ),
    );
    await tester.tap(find.text('Phát'));
    await tester.pumpAndSettle();
    expect(commands.plays, hasLength(1));
    expect(commands.plays.single.ids, hasLength(1));
    expect(find.text('Không phát được'), findsNothing);
  });

  testWidgets('top and shelves, no list rows: Phát reaches the player', (
    tester,
  ) async {
    final commands = await _open(
      tester,
      SearchResults(
        sections: [
          PageSection(
            title: 'Top result',
            layout: SectionLayout.top,
            cards: [topSong],
          ),
          PageSection(
            title: 'Playlists',
            layout: SectionLayout.shelf,
            cards: [playlistCard, albumCard],
          ),
        ],
        rowsLoaded: 0,
      ),
    );
    await tester.tap(find.text('Phát'));
    await tester.pumpAndSettle();
    expect(commands.plays, hasLength(1));
    expect(find.text('Không phát được'), findsNothing);
  });
}
