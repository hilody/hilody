import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';

import 'match_ui_support.dart';

void main() {
  late FakeMatcher matcher;
  late FakePlaybackCommands commands;

  setUp(() {
    matcher = FakeMatcher();
    commands = FakePlaybackCommands();
  });

  Future<void> tapFirst(WidgetTester tester) async {
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(3))),
      withRouter: true,
      overrides: matchOverrides(matcher, commands),
    );
    await tester.tap(find.text('Starboy 2'));
    await tester.pump();
  }

  testWidgets('only the tapped song plays, once a version is there', (
    tester,
  ) async {
    await tapFirst(tester);
    expect(commands.calls, isEmpty);
    expect(matcher.lookups.single.key.itemId, 's2');
    matcher.lookups.single.answer(const Matched(TrackId(4)));
    await tester.pumpAndSettle();
    expect(commands.calls.single.tracks, [const TrackId(4)]);
  });

  testWidgets('no playing source: the dialog', (tester) async {
    await tapFirst(tester);
    matcher.lookups.single.answer(const NoPlayer());
    await tester.pumpAndSettle();
    expect(find.text('Chưa có nguồn phát nhạc'), findsOneWidget);
    expect(find.text('Cài nguồn'), findsOneWidget);
    expect(commands.calls, isEmpty);
  });

  testWidgets('no network: a message, the row as it was', (tester) async {
    await tapFirst(tester);
    matcher.lookups.single.answer(const Offline());
    await tester.pumpAndSettle();
    expect(find.text('Không có mạng.'), findsOneWidget);
    expect(find.text('Đang tìm bản phát được…'), findsNothing);
    expect(commands.calls, isEmpty);
  });

  testWidgets('a source that plays plays its list and looks nothing up', (
    tester,
  ) async {
    final play = BrowsePlay();
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(3))),
      play: play,
      overrides: [
        onlineCapabilitiesProvider('audius')
            .overrideWithValue(const OnlineCapabilities()),
        matchedTracksProvider('audius').overrideWith(
          (ref) => throw StateError('read for a source that plays'),
        ),
        playMatcherProvider.overrideWithValue(matcher),
      ],
    );
    await tester.tap(find.text('Starboy 2'));
    await tester.pumpAndSettle();
    expect(play.calls.single.cards.map((c) => c.id), ['s0', 's1', 's2']);
    expect(play.calls.single.tapped, 2);
    expect(matcher.lookups, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
