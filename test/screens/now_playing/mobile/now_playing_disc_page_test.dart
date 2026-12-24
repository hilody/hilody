import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_cover_side_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/playback/domain/now_playing_cover.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/ui/play_mark_for.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_title_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import 'support/now_playing_cover_pixels.dart';

Future<UiHost> _open(
  WidgetTester tester, {
  Size size = const Size(393, 873),
  bool reduceMotion = false,
  NowPlayingCoverKind kind = NowPlayingCoverKind.disc,
  LyricsNowPlayingPlace place = LyricsNowPlayingPlace.card,
  List<Override> overrides = const [],
  bool cover = false,
}) async {
  tester.view.padding = const FakeViewPadding(top: 24);
  tester.view.viewPadding = const FakeViewPadding(top: 24);
  addTearDown(tester.view.reset);
  final host = await pumpPlayerPanel(
    tester,
    size: size,
    reduceMotion: reduceMotion,
    shellBody: const Center(child: Text('home page')),
    overrides: [
      playingLyricsLineProvider.overrideWithValue(3),
      playingLyricsProvider.overrideWithValue(
        PlayingLyrics(lyrics: LyricsShown(syncedLyrics(40))),
      ),
      if (cover) ...await plainCoverOverrides(tester, Colors.orange),
      ...overrides,
    ],
  );
  await host.run(tester, () async {
    await host.container.read(nowPlayingCoverProvider.notifier).set(kind);
    await host.container
        .read(lyricsNowPlayingPlaceProvider.notifier)
        .set(place);
  });
  await openNowPlaying(tester);
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
  return host;
}

/// How far the labels have turned.
double _angle(WidgetTester tester) => KRecordTurner.of(
  tester.element(find.byType(KRecord, skipOffstage: false).first),
).angle.value;

/// The labels move from one frame to the next.
Future<void> _expectTurning(WidgetTester tester) async {
  final at = _angle(tester);
  await tester.pump(const Duration(milliseconds: 100));
  expect(_angle(tester), isNot(at));
}

/// Nothing moves and no frame is asked for.
Future<void> _expectStill(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 2));
  await tester.pump(const Duration(seconds: 1));
  expect(tester.binding.hasScheduledFrame, isFalse);
}

Rect _box(WidgetTester tester) => tester.getRect(find.byType(KDiscCover).first);

void main() {
  testWidgets('the record stands behind the album cover in the square\'s '
      'place', (tester) async {
    await _open(tester, kind: NowPlayingCoverKind.square);
    final title = tester.getRect(find.byType(NowPlayingTitleRow));
    final square = tester.getSize(find.byType(NowPlayingCoverBox)).height;
    final host = ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingTitleRow)),
    );
    expect(find.byType(KDiscCover), findsNothing);
    await tester.runAsync(
      () => host
          .read(nowPlayingCoverProvider.notifier)
          .set(NowPlayingCoverKind.disc),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(find.byType(NowPlayingTitleRow)), title);
    expect(_box(tester).height, square);
    expect(_box(tester).width, _box(tester).height);
  });

  testWidgets('the label and the album cover are one decode, and so is the '
      'flight', (tester) async {
    await _open(tester, cover: true);
    await waitForPlainCover(tester);
    Iterable<RawImage> images(Finder of) => tester.widgetList<RawImage>(
      find.descendant(of: of, matching: find.byType(RawImage)),
    );
    final page = images(find.byType(KDiscCover).first).toList();
    expect(page, hasLength(2));
    expect(page[0].image!.isCloneOf(page[1].image!), isTrue);
    collapsePlayer(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final flying = images(find.byType(StripCover)).last;
    expect(flying.image!.isCloneOf(page[0].image!), isTrue);
    await settlePanel(tester);
  });

  testWidgets('the labels turn only while sound plays and the page is seen', (
    tester,
  ) async {
    final host = await _open(tester);
    await _expectTurning(tester);
    await host.run(tester, host.h.c.playPause);
    await _expectStill(tester);
    await host.run(tester, host.h.c.playPause);
    await tester.pump(const Duration(seconds: 1));
    await _expectTurning(tester);
    // Under the queue.
    host.container.read(nowPlayingPanelProvider.notifier).openQueue();
    await tester.pump();
    await settlePanel(tester, maxFrames: 120);
    await settleIo(tester);
    // The queue's own mark of the playing song asks for frames.
    final at = _angle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(_angle(tester), at);
    // Back: from where it stopped.
    host.container.read(nowPlayingPanelProvider.notifier).open();
    await tester.pump();
    expect(_angle(tester), at);
    await settlePanel(tester, maxFrames: 120);
    await tester.pump(const Duration(seconds: 1));
    await _expectTurning(tester);
    // In the background.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(milliseconds: 16));
    await _expectStill(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 16));
    await _expectTurning(tester);
    // Under a page that covers it.
    final context = tester.element(find.byType(KDiscCover).first);
    unawaited(
      Navigator.of(
        context,
        rootNavigator: true,
      ).push<void>(MaterialPageRoute(builder: (_) => const SizedBox.expand())),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await _expectStill(tester);
    Navigator.of(context, rootNavigator: true).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // As the mini player: no record at all.
    collapsePlayer(tester);
    await tester.pump();
    await settlePanel(tester);
    expect(find.byType(KRecord, skipOffstage: false), findsNothing);
    await _expectStill(tester);
  });

  testWidgets('waiting for sound, the labels stand', (tester) async {
    await _open(
      tester,
      overrides: [isWaitingForSoundProvider.overrideWithValue(true)],
    );
    final at = _angle(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(_angle(tester), at);
  });

  testWidgets('reduced motion turns nothing', (tester) async {
    await _open(tester, reduceMotion: true);
    final at = _angle(tester);
    await _expectStill(tester);
    expect(_angle(tester), at);
  });

  testWidgets('the neighbour\'s record stands a step away', (tester) async {
    await _open(tester);
    final box = _box(tester);
    final g = await tester.startGesture(box.center);
    await g.moveBy(const Offset(-60, 0));
    await tester.pump();
    final next = tester.getRect(find.byType(KDiscCover).last);
    expect(
      next.left - _box(tester).left,
      closeTo(discCoverStep(393, box.width), 0.5),
    );
    await g.cancel();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the lyrics side covers the box, and nothing turns under it', (
    tester,
  ) async {
    final host = await _open(tester, place: LyricsNowPlayingPlace.cover);
    await _expectTurning(tester);
    host.container.read(lyricsCoverSideProvider.notifier).turn();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final at = _angle(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(_angle(tester), at);
  });

  testWidgets('the record goes early in a flight and comes back late', (
    tester,
  ) async {
    await _open(tester);
    double opacity() => KPanelFade.opacityOfRenderObject(
      tester.renderObject(
        find
            .ancestor(
              of: find.byType(KRecord),
              matching: find.byType(KPanelFade),
            )
            .first,
      ),
    )!;
    expect(opacity(), 1);
    final state = panelState(tester);
    final g = await tester.startGesture(const Offset(200, 200));
    await g.moveBy(const Offset(0, 40));
    // Past the slop the flight begins.
    await g.moveBy(const Offset(0, 40));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(state.value, lessThan(1));
    final at = _angle(tester);
    var last = state.value;
    while (state.value > 0.5) {
      await g.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 16));
      if (state.value < 0.7) expect(opacity(), 0);
      if (state.value > 0.7 && state.value < 1) {
        expect(opacity(), closeTo((state.value - 0.7) / 0.3, 0.02));
      }
      expect(state.value, lessThan(last));
      last = state.value;
    }
    // Stopped where the flight found them.
    expect(_angle(tester), at);
    await g.up();
    await settlePanel(tester);
  });

  testWidgets('a window as wide as high keeps the kind\'s record in the '
      'square\'s place', (tester) async {
    await _open(tester, size: const Size(800, 800));
    expect(find.byType(KDiscCover), findsWidgets);
    expect(find.byType(CoverSwiper), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
