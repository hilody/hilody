import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show OffsetLayer;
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
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/play_mark_for.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_title_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_stage.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody/src/foundation/format/duration_clock.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/playback_scrub_provider.dart';
import 'package:hilody/src/playback/ui/playback_time_row.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover_sides.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_turntable.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import 'support/now_playing_cover_pixels.dart';

/// The test phone: its screen, pixel ratio and status bar, in pixels.
const _phone = Size(1080, 2400);
const _ratio = 2.75;
const double _statusBar = 103;

Future<UiHost> _open(
  WidgetTester tester, {
  Size size = const Size(393, 873),
  bool reduceMotion = false,
  NowPlayingCoverKind kind = NowPlayingCoverKind.disc,
  LyricsNowPlayingPlace place = LyricsNowPlayingPlace.card,
  List<Override> overrides = const [],
  bool cover = false,
  bool phone = false,
}) async {
  if (phone) size = _phone / _ratio;
  tester.view.padding = const FakeViewPadding(top: 24);
  tester.view.viewPadding = const FakeViewPadding(top: 24);
  addTearDown(tester.view.reset);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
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
  if (phone) {
    const padding = FakeViewPadding(top: _statusBar, bottom: 48);
    tester.view.devicePixelRatio = _ratio;
    tester.view.physicalSize = _phone;
    tester.view.padding = padding;
    tester.view.viewPadding = padding;
  }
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

/// The engine fake reports no length; the arm needs one to seek.
final _fourMinutes = playbackPositionProvider.overrideWith(
  (ref) => Stream.value(
    const PlaybackPosition(
      entryId: 1,
      position: Duration(seconds: 100),
      duration: Duration(minutes: 4),
    ),
  ),
);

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

/// Where the label of the playing record stands.
Offset _labelBox(WidgetTester tester) {
  final g = tester.widget<KTonearm>(find.byType(KTonearm)).geometry;
  return tester.getTopLeft(find.byType(NowPlayingTurntableStage)) + g.centre;
}

/// A point on the arm's tube and the place the arm shows.
Offset _onArm(WidgetTester tester) {
  final g = tester.widget<KTonearm>(find.byType(KTonearm)).geometry;
  final at = tester.widget<KTonearm>(find.byType(KTonearm));
  final fraction = at.duration == null
      ? 0.0
      : at.position.inMilliseconds / at.duration!.inMilliseconds;
  final (end, _) = g.armAt(g.angleOf(fraction));
  return tester.getTopLeft(find.byType(KTonearm)) +
      Offset.lerp(g.pivot, end, 0.6)!;
}

/// The flying label has no straight side: the screen itself cuts what is past
/// it.
void _expectNoStraightSide(WidgetTester tester) {
  final clip = find.ancestor(
    of: find.byType(StripCover),
    matching: find.byType(ClipRect),
  );
  if (clip.evaluate().isEmpty) return;
  final size = tester.getSize(clip.first);
  final cut = tester.widget<ClipRect>(clip.first).clipper?.getClip(size);
  if (cut == null) return;
  expect(cut.left, lessThan(0));
  expect(cut.right, greaterThan(size.width));
}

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
    final covers = find.descendant(
      of: find.byType(KDiscCover).first,
      matching: find.byType(TrackCover),
    );
    // Each draws the thumb it started from under its own picture.
    final page = [
      for (var i = 0; i < covers.evaluate().length; i++)
        images(covers.at(i)).last,
    ];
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
    // Cut round, as the square cover is.
    expect(
      find.descendant(
        of: find.byType(NowPlayingCoverSides),
        matching: find.byWidgetPredicate(
          (w) => w is ClipRRect && w.borderRadius == KRadius.lg,
        ),
      ),
      findsOneWidget,
    );
  });

  for (final kind in [
    NowPlayingCoverKind.disc,
    NowPlayingCoverKind.turntable,
  ]) {
    testWidgets('the record goes early in a flight and comes back late, '
        '${kind.name}', (tester) async {
      await _open(tester, kind: kind);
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
  }

  for (final kind in [
    NowPlayingCoverKind.disc,
    NowPlayingCoverKind.turntable,
    NowPlayingCoverKind.square,
    NowPlayingCoverKind.bleed,
  ]) {
    final waits =
        kind == NowPlayingCoverKind.disc ||
        kind == NowPlayingCoverKind.turntable;
    testWidgets('the strip\'s ground comes in '
        '${waits ? 'after the record has gone' : 'with the way'}, '
        '${kind.name}', (tester) async {
      final host = await _open(tester, kind: kind);
      final ground = find.ancestor(
        of: find.descendant(
          of: find.byType(QueueStage),
          matching: find.byType(CoverTintBackground),
        ),
        matching: find.byType(FadeTransition),
      );
      final panel = host.container.read(nowPlayingPanelProvider.notifier);
      // From the page, back, and straight from the mini player.
      for (final (fromMini, go) in [
        (false, panel.openQueue),
        (false, panel.open),
        (true, panel.openQueue),
      ]) {
        if (fromMini) {
          collapsePlayer(tester);
          await tester.pump();
          await settlePanel(tester);
          await settleIo(tester);
        }
        go();
        final seen = <double>[];
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (ground.evaluate().isNotEmpty) {
            final way = (panelState(tester).value - 1).clamp(0.0, 1.0);
            seen.add(way);
            expect(
              tester.widget<FadeTransition>(ground.first).opacity.value,
              closeTo(waits ? ((way - 0.3) / 0.7).clamp(0.0, 1.0) : way, 0.001),
              reason: 'at $way of the way',
            );
          }
          if (panelState(tester).settled.value) break;
        }
        expect(seen.any((w) => w > 0.05 && w < 0.3), isTrue);
        await settlePanel(tester, maxFrames: 120);
        await settleIo(tester);
      }
    });
  }

  testWidgets('a window as wide as high keeps the kind\'s record in the '
      'square\'s place', (tester) async {
    await _open(tester, size: const Size(800, 800));
    expect(find.byType(KDiscCover), findsWidgets);
    expect(find.byType(CoverSwiper), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the turntable runs from the top edge, without a seek band', (
    tester,
  ) async {
    await _open(tester, kind: NowPlayingCoverKind.turntable);
    final stage = tester.getRect(find.byType(NowPlayingTurntableStage));
    expect((stage.left, stage.top, stage.width), (0, 0, 393));
    expect(find.byType(PlaybackWaveformSeekBar), findsNothing);
    expect(find.byType(PlaybackTimeRow), findsOneWidget);
    expect(
      tester.getRect(find.byType(NowPlayingTitleRow)).top,
      greaterThanOrEqualTo(stage.bottom + 8),
    );
    expect(find.byType(KTonearm), findsOneWidget);
    expect(find.byType(KStatusScrim), findsOneWidget);
    // It goes with the stage in a flight.
    expect(
      find.ancestor(
        of: find.byType(KStatusScrim),
        matching: find.descendant(
          of: find.byType(NowPlayingTurntableStage),
          matching: find.byType(KPanelFade),
        ),
      ),
      findsOneWidget,
    );
    expect(statusBarIcons(tester), isNotNull);
  });

  testWidgets('the turntable ends on a whole pixel, and nothing marks its '
      'foot', (tester) async {
    await _open(
      tester,
      kind: NowPlayingCoverKind.turntable,
      phone: true,
      cover: true,
    );
    await waitForPlainCover(tester);
    final foot =
        tester.getRect(find.byType(NowPlayingTurntableStage)).bottom * _ratio;
    expect(foot, closeTo(foot.roundToDouble(), 1e-6));
    final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
    await tester.runAsync(() async {
      final image = await layer.toImage(Offset.zero & _phone);
      final data = (await image.toByteData())!;
      int green(int x, int y) => data.getUint8((y * image.width + x) * 4 + 1);
      // Beside and under the record.
      for (final x in [2, 100, 200, 400, 900]) {
        final below = green(x, foot.round() + 1);
        for (var y = foot.round() - 3; y <= foot.round(); y++) {
          expect(green(x, y), closeTo(below, 3), reason: 'row $y at $x');
        }
      }
      image.dispose();
    });
  });

  testWidgets('a window that is wide draws the square, one too low the full '
      'bleed', (tester) async {
    await _open(
      tester,
      kind: NowPlayingCoverKind.turntable,
      size: const Size(360, 640),
    );
    expect(find.byType(NowPlayingTurntableStage), findsNothing);
    expect(find.byType(PlaybackWaveformSeekBar), findsOneWidget);
    expect(find.byType(KGroundFade), findsOneWidget);
    expect(find.byType(KRecord), findsNothing);
    tester.view.physicalSize = const Size(800, 800);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(KGroundFade), findsNothing);
    expect(find.byType(NowPlayingTurntableStage), findsNothing);
  });

  testWidgets('a drag of the arm seeks, the time row follows and the records '
      'take no swipe', (tester) async {
    final host = await _open(
      tester,
      kind: NowPlayingCoverKind.turntable,
      overrides: [_fourMinutes],
    );
    final entry = host.container.read(nowPlayingProvider).value?.entryId;
    final at = _onArm(tester);
    final arm = await tester.startGesture(at);
    await arm.moveBy(const Offset(-40, -20));
    await arm.moveBy(const Offset(-20, -10));
    await tester.pump();
    final scrub = host.container.read(playbackScrubProvider);
    expect(scrub, isNotNull);
    expect(
      find.descendant(
        of: find.byType(PlaybackTimeRow),
        matching: find.text(
          formatClock(Duration(seconds: scrub!.at.inSeconds)),
        ),
      ),
      findsOneWidget,
    );
    Future<void> swipeRecord() async {
      final swipe = await tester.startGesture(const Offset(200, 180));
      await swipe.moveBy(const Offset(-40, 0));
      await swipe.moveBy(const Offset(-340, 0));
      await host.run(tester, swipe.up);
      await tester.pump(const Duration(seconds: 1));
      await host.run(tester, () async {});
    }

    // A second finger swipes the record.
    await swipeRecord();
    expect(host.container.read(nowPlayingProvider).value?.entryId, entry);
    await host.run(tester, arm.up);
    expect(
      host.h.engine.commands.where((c) => c.startsWith('seek:')),
      hasLength(1),
    );
    // Let go, the records take a swipe again.
    await swipeRecord();
    expect(
      host.container.read(nowPlayingProvider).value?.entryId,
      isNot(entry),
    );
  });

  // Ways in the phone's pixels, sideways and down along the arm.
  for (final way in const [Offset(-130, 75), Offset(-106, 106)]) {
    testWidgets('a drag from the arm by $way seeks and moves no record', (
      tester,
    ) async {
      final host = await _open(
        tester,
        kind: NowPlayingCoverKind.turntable,
        phone: true,
        overrides: [_fourMinutes],
      );
      final record = tester.getRect(find.byType(KRecord).first);
      final entry = host.container.read(nowPlayingProvider).value?.entryId;
      final arm = await tester.startGesture(_onArm(tester));
      for (var i = 0; i < 10; i++) {
        await arm.moveBy(way / _ratio / 10);
      }
      await tester.pump();
      expect(host.container.read(playbackScrubProvider), isNotNull);
      expect(tester.getRect(find.byType(KRecord).first), record);
      await host.run(tester, arm.up);
      expect(
        host.h.engine.commands.where((c) => c.startsWith('seek:')),
        hasLength(1),
      );
      expect(host.container.read(nowPlayingProvider).value?.entryId, entry);
    });
  }

  testWidgets('a drag straight down from the arm pulls the page', (
    tester,
  ) async {
    final host = await _open(
      tester,
      kind: NowPlayingCoverKind.turntable,
      phone: true,
      overrides: [_fourMinutes],
    );
    final arm = await tester.startGesture(_onArm(tester));
    for (var i = 0; i < 6; i++) {
      await arm.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(panelState(tester).value, lessThan(1));
    expect(host.container.read(playbackScrubProvider), isNull);
    await arm.up();
    await settlePanel(tester, maxFrames: 120);
  });

  testWidgets('a swipe lifts the arm, moves the records a step apart and '
      'changes the song', (tester) async {
    final host = await _open(tester, kind: NowPlayingCoverKind.turntable);
    final g = tester.widget<KTonearm>(find.byType(KTonearm)).geometry;
    final slab = tester.getRect(find.byType(KTurntableSlab));
    final entry = host.container.read(nowPlayingProvider).value?.entryId;
    final swipe = await tester.startGesture(const Offset(200, 180));
    await swipe.moveBy(const Offset(-40, 0));
    await tester.pump();
    expect(
      tester.widget<KTonearm>(find.byType(KTonearm)).lift!.value,
      greaterThan(0),
    );
    final records = tester.widgetList(find.byType(KRecord)).length;
    expect(records, greaterThan(1));
    expect(
      tester.getRect(find.byType(KRecord).last).left -
          tester.getRect(find.byType(KRecord).first).left,
      closeTo(turntableStep(g), 0.5),
    );
    expect(tester.getRect(find.byType(KTurntableSlab)), slab);
    await swipe.moveBy(const Offset(-340, 0));
    await host.run(tester, swipe.up);
    await tester.pump(const Duration(seconds: 1));
    await host.run(tester, () async {});
    expect(
      host.container.read(nowPlayingProvider).value?.entryId,
      isNot(entry),
    );
  });

  for (final (kind, name) in [
    (NowPlayingCoverKind.disc, 'Đĩa'),
    (NowPlayingCoverKind.turntable, 'Mâm đĩa'),
  ]) {
    testWidgets('on $name a swipe changes the song past a quarter of the page, '
        'also with the finger still before the release', (tester) async {
      final host = await _open(tester, kind: kind, phone: true);
      int? entry() => host.container.read(nowPlayingProvider).value?.entryId;
      // [way] in the phone's pixels, in five moves [apart] ms from each other.
      Future<bool> swipes(int way, {required int apart, int rest = 0}) async {
        final before = entry();
        var at = Duration.zero;
        final finger = await tester.startGesture(const Offset(370, 200));
        for (var i = 0; i < 5; i++) {
          at += Duration(milliseconds: apart);
          await tester.pump(Duration(milliseconds: apart));
          await finger.moveBy(Offset(-way / 5 / _ratio, 0), timeStamp: at);
        }
        await tester.pump(Duration(milliseconds: rest));
        await host.run(tester, () => finger.up(timeStamp: at));
        await tester.pump(const Duration(seconds: 1));
        await host.run(tester, () async {});
        await tester.pump(const Duration(seconds: 1));
        return entry() != before;
      }

      // 20 % and 30 % of the page, too slow to be a flick.
      expect(await swipes(216, apart: 600), isFalse);
      expect(await swipes(324, apart: 600), isTrue);
      expect(await swipes(800, apart: 20, rest: 50), isTrue);
    });
  }

  testWidgets(
    'Mâm đĩa\'s lyrics side covers the stage, without record and arm',
    (tester) async {
      final host = await _open(
        tester,
        kind: NowPlayingCoverKind.turntable,
        place: LyricsNowPlayingPlace.cover,
        overrides: [_fourMinutes],
      );
      await _expectTurning(tester);
      host.container.read(lyricsCoverSideProvider.notifier).turn();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester.getRect(find.byType(NowPlayingCoverSides)),
        tester.getRect(find.byType(NowPlayingTurntableStage)),
      );
      final arm = await tester.startGesture(_onArm(tester));
      await arm.moveBy(const Offset(-40, -20));
      await arm.moveBy(const Offset(-20, -10));
      await tester.pump();
      expect(host.container.read(playbackScrubProvider), isNull);
      await arm.cancel();
      final at = _angle(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(_angle(tester), at);
    },
  );

  for (final (playing, toQueue) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    testWidgets('the flying label starts and lands as the resting one looks, '
        '${playing ? 'playing' : 'paused'}, '
        '${toQueue ? 'to the queue' : 'to the mini player'}', (tester) async {
      final host = await _open(
        tester,
        kind: NowPlayingCoverKind.turntable,
        cover: true,
      );
      await waitForPlainCover(tester);
      // About a quarter turn, where a streak that turned would be gone.
      for (var i = 0; i < 35; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(_angle(tester), closeTo(math.pi / 2, 0.4));
      if (!playing) await host.run(tester, host.h.c.playPause);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      final r =
          tester.widget<KTonearm>(find.byType(KTonearm)).geometry.record.width /
          2;
      // Beside the centre, in the streak of light, on the ring, on the hole.
      final offsets = [
        Offset(r * 0.3, 0),
        Offset(r * 0.25, r * 0.25),
        Offset(r * turntableLabelShare + 0.5, 0),
        Offset.zero,
      ];
      final label = _labelBox(tester);
      final rest = await windowPixels(tester, [
        for (final o in offsets) label + o,
      ]);
      Future<void> expectAsAtRest(String when) async {
        await settleIo(tester);
        final centre = tester.getRect(find.byType(StripCover)).center;
        final now = await windowPixels(tester, [
          for (final o in offsets) centre + o,
        ]);
        for (var i = 0; i < offsets.length; i++) {
          expect(
            math.max(
              (now[i].r - rest[i].r).abs(),
              math.max(
                (now[i].g - rest[i].g).abs(),
                (now[i].b - rest[i].b).abs(),
              ),
            ),
            lessThan(12 / 255),
            reason: '$when, point $i: ${now[i]} against ${rest[i]}',
          );
        }
      }

      TestGesture? g;
      if (toQueue) {
        host.container.read(nowPlayingPanelProvider.notifier).openQueue();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 4));
      } else {
        g = await tester.startGesture(const Offset(200, 200));
        await g.moveBy(const Offset(0, 40));
        await g.moveBy(const Offset(0, -2));
        await tester.pump();
      }
      await expectAsAtRest('leaving');
      if (g != null) {
        // Away from both ends it is off its record; then back.
        await g.moveBy(const Offset(0, 300));
        await tester.pump();
        expect(
          tester.widget<KRecordLabel>(find.byType(KRecordLabel)).strength,
          0,
        );
        await g.moveBy(const Offset(0, -300));
        await tester.pump();
        await expectAsAtRest('turned back');
        await g.up();
      }
      await settlePanel(tester, maxFrames: 120);
      await settleIo(tester);
    });
  }

  for (final resume in [false, true]) {
    testWidgets('${resume ? 'resumed' : 'paused'} in the queue, the label '
        'lands in the colour it flew in', (tester) async {
      final host = await _open(
        tester,
        kind: NowPlayingCoverKind.turntable,
        cover: true,
      );
      await waitForPlainCover(tester);
      if (resume) await host.run(tester, host.h.c.playPause);
      await tester.pump(const Duration(seconds: 1));
      final beside = Offset(
        tester.widget<KTonearm>(find.byType(KTonearm)).geometry.record.width *
            0.15,
        0,
      );
      final label = _labelBox(tester) + beside;
      final panel = host.container.read(nowPlayingPanelProvider.notifier);
      panel.openQueue();
      await tester.pump();
      await settlePanel(tester, maxFrames: 120);
      await settleIo(tester);
      await host.run(tester, host.h.c.playPause);
      await tester.pump(const Duration(seconds: 1));
      panel.open();
      Color? flew;
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final flying = find.byType(StripCover);
        if (flying.evaluate().isEmpty) {
          if (flew != null) break;
          continue;
        }
        flew = (await windowPixels(tester, [
          tester.getRect(flying).center + beside,
        ])).single;
      }
      final rest = (await windowPixels(tester, [label])).single;
      expect(
        math.max(
          (flew!.r - rest.r).abs(),
          math.max((flew.g - rest.g).abs(), (flew.b - rest.b).abs()),
        ),
        lessThan(12 / 255),
        reason: '$flew against $rest',
      );
      await settlePanel(tester, maxFrames: 120);
      await settleIo(tester);
    });
  }

  for (final toQueue in [false, true]) {
    testWidgets(
      'the label flies ${toQueue ? 'to the queue' : 'to the mini '
                'player'}, turning upright from its angle',
      (tester) async {
        final host = await _open(
          tester,
          kind: NowPlayingCoverKind.turntable,
          cover: true,
        );
        // Well past half a turn: the short way goes back through it.
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final angle = _angle(tester);
        expect(angle, greaterThan(math.pi));
        final label = _labelBox(tester);
        if (toQueue) {
          host.container.read(nowPlayingPanelProvider.notifier).openQueue();
        } else {
          collapsePlayer(tester);
        }
        var sawStart = false;
        var last = double.infinity;
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          final flying = find.byType(StripCover);
          if (flying.evaluate().isEmpty) continue;
          final turn = find.descendant(
            of: flying,
            matching: find.byType(Transform),
          );
          final matrix = turn.evaluate().isEmpty
              ? Matrix4.identity()
              : tester.widget<Transform>(turn.first).transform;
          final turned = math.atan2(matrix.entry(1, 0), matrix.entry(0, 0));
          _expectNoStraightSide(tester);
          if (!sawStart) {
            sawStart = true;
            // It leaves from the label, at the label's angle.
            expect(turned, closeTo(angle - 2 * math.pi, 0.2));
            expect(tester.getRect(flying).center.dx, closeTo(label.dx, 20));
            expect(tester.getRect(flying).center.dy, closeTo(label.dy, 20));
          }
          expect(turned, lessThanOrEqualTo(0.001));
          expect(turned.abs(), lessThanOrEqualTo(last + 0.001));
          last = turned.abs();
          if (panelState(tester).settled.value) break;
        }
        expect(sawStart, isTrue);
        expect(last, lessThan(0.1));
        await settlePanel(tester, maxFrames: 120);
        await settleIo(tester);
      },
    );
  }

  for (final drag in [false, true]) {
    testWidgets('the label has no straight side on the way up from the mini '
        'player, by ${drag ? 'drag' : 'tap'}', (tester) async {
      await _open(tester, kind: NowPlayingCoverKind.turntable, cover: true);
      collapsePlayer(tester);
      await tester.pump();
      await settlePanel(tester);
      await settleIo(tester);
      var seen = 0;
      Future<void> frame() async {
        await tester.pump(const Duration(milliseconds: 16));
        if (find.byType(StripCover).evaluate().isEmpty) return;
        _expectNoStraightSide(tester);
        seen++;
      }

      if (drag) {
        final g = await tester.startGesture(
          tester.getCenter(find.byType(MiniPlayer)),
        );
        for (var i = 0; i < 20; i++) {
          await g.moveBy(const Offset(0, -30));
          await frame();
        }
        await g.up();
      } else {
        await tester.tap(find.byType(MiniPlayer));
        await tester.pump();
      }
      for (var i = 0; i < 80 && !panelState(tester).settled.value; i++) {
        await frame();
      }
      expect(seen, greaterThan(5));
      await settlePanel(tester, maxFrames: 120);
      await settleIo(tester);
    });
  }
}
