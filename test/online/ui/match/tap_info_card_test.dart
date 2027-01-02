import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/ui/source/tab_page.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:material_ui/material_ui.dart';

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
      disableAnimations: true,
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

  void coverWithAPage(WidgetTester tester) => tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .push(MaterialPageRoute<void>(builder: (_) => const Text('over')));

  void openNowPlaying(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(TabPage)))
          .read(nowPlayingPanelProvider.notifier)
          .open();

  void popThePage(WidgetTester tester) =>
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();

  void closeNowPlaying(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(TabPage)))
          .read(nowPlayingPanelProvider.notifier)
          .close();

  for (final (where, cover, uncover) in [
    ('another page', coverWithAPage, popThePage),
    ('Now Playing', openNowPlaying, closeNowPlaying),
  ]) {
    testWidgets('under $where: no sheet opens, the row stays unsure', (
      tester,
    ) async {
      await tapFirst(tester);
      cover(tester);
      await tester.pumpAndSettle();
      matcher.lookups.single.answer(
        Unsure([version('yt', 'Hello', ms: 260000)]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chọn bản'), findsNothing);
      // A covered row redraws once it is back.
      uncover(tester);
      await tester.pumpAndSettle();
      expect(find.text('Chưa chắc đúng bản · chạm để chọn'), findsOneWidget);
    });

    testWidgets('under $where: no "no source" dialog', (tester) async {
      await tapFirst(tester);
      cover(tester);
      await tester.pumpAndSettle();
      matcher.lookups.single.answer(const NoPlayer());
      await tester.pumpAndSettle();
      expect(find.text('Chưa có nguồn phát nhạc'), findsNothing);
    });
  }

  testWidgets('the page is gone: a sure version still plays', (tester) async {
    await tapFirst(tester);
    await tester.pumpWidget(const SizedBox());
    matcher.lookups.single.answer(const Matched(TrackId(4)));
    await tester.pumpAndSettle();
    expect(commands.calls.single.tracks, [const TrackId(4)]);
  });

  testWidgets('a source that plays plays its list and looks nothing up', (
    tester,
  ) async {
    final play = BrowsePlay();
    var reads = 0;
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(3))),
      play: play,
      overrides: [
        onlineCapabilitiesProvider('audius')
            .overrideWithValue(const OnlineCapabilities()),
        matchedTracksProvider('audius').overrideWith((ref) {
          reads++;
          return Stream.value(const {});
        }),
        playMatcherProvider.overrideWithValue(matcher),
      ],
    );
    await tester.tap(find.text('Starboy 2'));
    await tester.pumpAndSettle();
    expect(play.calls.single.cards.map((c) => c.id), ['s0', 's1', 's2']);
    expect(play.calls.single.tapped, 2);
    expect(matcher.lookups, isEmpty);
    expect(reads, 0);
  });
}
