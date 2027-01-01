import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'match_ui_support.dart';

void main() {
  late FakeMatcher matcher;
  late FakePlaybackCommands commands;

  setUp(() {
    matcher = FakeMatcher();
    commands = FakePlaybackCommands();
  });

  testWidgets('a tapped row says it is looking, then that none was found', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(2))),
      withRouter: true,
      disableAnimations: true,
      overrides: matchOverrides(matcher, commands),
    );
    await tester.tap(find.text('Blinding Lights 0'));
    await tester.pump();
    expect(find.text('Đang tìm bản phát được…'), findsOneWidget);
    expect(find.byType(KSpinner), findsOneWidget);

    matcher.lookups.single.answer(const NotFound());
    await tester.pumpAndSettle();
    // The sheet is open with its empty state; close it.
    expect(find.text('Không thấy bản phát được nào.'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Không thấy bản phát được'), findsOneWidget);
    expect(find.byType(KSpinner), findsNothing);
    final card = tester.widget<KMediaCard>(find.byType(KMediaCard).first);
    expect(card.dimmed, isTrue);
  });

  testWidgets('an unsure row says so and opens the sheet again', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(1))),
      withRouter: true,
      overrides: matchOverrides(matcher, commands),
    );
    await tester.tap(find.text('Blinding Lights 0'));
    await tester.pump();
    matcher.lookups.single.answer(Unsure([version('yt', 'Hello', ms: 260000)]));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Chưa chắc đúng bản · chạm để chọn'), findsOneWidget);

    await tester.tap(find.text('Blinding Lights 0'));
    await tester.pumpAndSettle();
    expect(find.text('Chọn bản'), findsOneWidget);
    expect(matcher.lookups, hasLength(1));
  });

  testWidgets('large text: the row keeps the artist and "tap to choose"', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(1))),
      withRouter: true,
      width: 360,
      textScale: 2,
      overrides: matchOverrides(matcher, commands),
    );
    await tester.tap(find.text('Blinding Lights 0'));
    await tester.pump();
    matcher.lookups.single.answer(Unsure([version('yt', 'Hello', ms: 260000)]));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('chạm để chọn'), findsOneWidget);
    expect(find.textContaining('The Weeknd'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a version picked for a tapped row is stored and plays', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(1))),
      withRouter: true,
      overrides: matchOverrides(matcher, commands),
    );
    await tester.tap(find.text('Blinding Lights 0'));
    await tester.pump();
    final found = version('yt', 'Hello', ms: 260000);
    matcher.lookups.single.answer(Unsure([found]));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    expect(matcher.chosen, [found.item]);
    expect(commands.calls.single.tracks, [const TrackId(9)]);
  });

  testWidgets('the top result, shelf card and row say where they play from', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(
        loadedSections([
          PageSection(
            layout: SectionLayout.top,
            cards: [song('top', 'Starboy')],
          ),
          PageSection(
            title: 'Shelf',
            layout: SectionLayout.shelf,
            cards: [song('shelf', 'Levitating')],
          ),
          PageSection(
            title: 'List',
            layout: SectionLayout.list,
            cards: [song('row', 'Shape of You')],
          ),
        ]),
      ),
      overrides: matchOverrides(
        matcher,
        commands,
        matched: {
          'top': (track: const TrackId(1), targetInstall: 'yt'),
          'shelf': (track: const TrackId(2), targetInstall: 'yt'),
          'row': (track: const TrackId(3), targetInstall: null),
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Phát từ YouTube'), findsNWidgets(2));
    expect(find.text('Phát từ bản trong Thư viện'), findsOneWidget);
  });

  testWidgets('only the row whose version plays is marked', (tester) async {
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(2))),
      overrides: [
        ...matchOverrides(
          matcher,
          commands,
          matched: {
            's0': (track: const TrackId(1), targetInstall: 'yt'),
            's1': (track: const TrackId(2), targetInstall: 'yt'),
          },
        ),
        isCurrentTrackProvider(const TrackId(1)).overrideWithValue(false),
        isCurrentTrackProvider(const TrackId(2)).overrideWithValue(true),
      ],
    );
    await tester.pump();
    final cards = tester.widgetList<KMediaCard>(find.byType(KMediaCard));
    expect([for (final c in cards) c.current], [false, true]);
    expect([for (final c in cards) c.line3Accent], [false, true]);
  });
}
