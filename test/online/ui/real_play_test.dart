import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/browse/play_actions.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/data/tracks/online_track_writer.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';

import '../../support/fake_playback_commands.dart';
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
    // reuse-ok: test-real-sleep: simulated-latency: a writer that answers after real time, so the page has frames to drop anything not kept alive
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return [for (var i = 0; i < cards.length; i++) TrackId(i + 1)];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The `playTracks` calls of [commands].
List<PlayTracksCall> _plays(FakePlaybackCommands commands) =>
    commands.calls.whereType<PlayTracksCall>().toList();

/// The page with the real [OnlinePlayAction] over a fake writer and player.
Future<FakePlaybackCommands> _open(
  WidgetTester tester,
  SearchResults view,
) async {
  final commands = FakePlaybackCommands();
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
    expect(_plays(commands), hasLength(1));
    expect(_plays(commands).single.tracks, hasLength(1));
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
    expect(_plays(commands), hasLength(1));
    expect(find.text('Không phát được'), findsNothing);
  });
}
