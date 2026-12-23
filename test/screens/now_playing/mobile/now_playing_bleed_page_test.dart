import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/media/domain/cover_files.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/lyrics/state/lyrics_cover_side_provider.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/playback/domain/now_playing_cover.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/playback/state/cover_top_color_provider.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover_sides.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_title_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:path/path.dart' as p;
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import '../../../support/test_app_paths.dart';

const _bar = 24.0;

/// What the top of the playing song's cover is taken to be.
class _Top extends Notifier<Color> {
  @override
  Color build() => Colors.black;

  void set(Color color) => state = color;
}

final _top = NotifierProvider<_Top, Color>(_Top.new);

Future<UiHost> _open(
  WidgetTester tester, {
  Size size = const Size(393, 873),
  double textScale = 1,
  bool reduceMotion = false,
  NowPlayingCoverKind kind = NowPlayingCoverKind.bleed,
  LyricsNowPlayingPlace place = LyricsNowPlayingPlace.card,
  ValueNotifier<Brightness>? brightness,
  List<Override> overrides = const [],
  bool readTop = true,
}) async {
  tester.view.padding = const FakeViewPadding(top: _bar);
  tester.view.viewPadding = const FakeViewPadding(top: _bar);
  addTearDown(tester.view.reset);
  final host = await pumpPlayerPanel(
    tester,
    size: size,
    textScale: textScale,
    reduceMotion: reduceMotion,
    shellBody: const Center(child: Text('home page')),
    brightness: brightness,
    overrides: [
      if (readTop)
        coverTopColorProvider.overrideWith((ref, id) async => ref.watch(_top)),
      playingLyricsLineProvider.overrideWithValue(3),
      playingLyricsProvider.overrideWithValue(
        PlayingLyrics(lyrics: LyricsShown(syncedLyrics(40))),
      ),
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
  await settleIo(tester);
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
  return host;
}

/// The picture of the playing song (the neighbours stand off the page).
Rect _picture(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byType(CoverSwiper),
        matching: find.byType(TrackCover),
      )
      .first,
);

/// The icons the panel asks of the status bar; null when it asks nothing.
Brightness? _icons(WidgetTester tester) {
  final region = find.byWidgetPredicate(
    (w) =>
        w is AnnotatedRegion<SystemUiOverlayStyle> &&
        w.value.statusBarIconBrightness != null &&
        w.value.systemNavigationBarIconBrightness == null &&
        w.child is SizedBox,
  );
  if (region.evaluate().isEmpty) return null;
  return tester
      .widget<AnnotatedRegion<SystemUiOverlayStyle>>(region)
      .value
      .statusBarIconBrightness;
}

/// The pixels of the whole window at [points].
Future<List<Color>> _pixels(WidgetTester tester, List<Offset> points) async {
  final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  final colors = await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size);
    final data = (await image.toByteData())!;
    final out = [
      for (final p in points)
        () {
          final i = (p.dy.floor() * image.width + p.dx.floor()) * 4;
          return Color.fromARGB(
            255,
            data.getUint8(i),
            data.getUint8(i + 1),
            data.getUint8(i + 2),
          );
        }(),
    ];
    image.dispose();
    return out;
  });
  return colors!;
}

int _channels(Color a, Color b) => [
  (a.r - b.r).abs(),
  (a.g - b.g).abs(),
  (a.b - b.b).abs(),
].map((d) => (d * 255).round()).reduce(math.max);

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// Overrides under which every song has a plain white cover on disk.
Future<List<Override>> _whiteCover(WidgetTester tester) async {
  const key = 'ab/0123456789abcdef0123456789abcdef';
  final cache = Directory.systemTemp.createTempSync('bleed_cover');
  addTearDown(() => cache.deleteSync(recursive: true));
  await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.white, BlendMode.src);
    final image = await recorder.endRecording().toImage(64, 64);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    image.dispose();
    for (final size in CoverSize.values) {
      File(p.join(cache.path, coverRelativePath(key, size)))
        ..createSync(recursive: true)
        ..writeAsBytesSync(png.buffer.asUint8List());
    }
  });
  return [
    appPathsProvider.overrideWithValue(TestAppPaths.single(cache)),
    trackInfoProvider.overrideWith(
      (ref, id) => Stream.value(
        TrackInfo(
          id: id,
          title: 'Song',
          status: TrackAvailability.present,
          relPath: 'a.mp3',
          coverKey: key,
        ),
      ),
    ),
  ];
}

void main() {
  test('the cover is square by default and for a kind not known', () {
    expect(nowPlayingCoverSetting.defaultValue, NowPlayingCoverKind.square);
    expect(() => nowPlayingCoverSetting.decode('disc'), throwsFormatException);
  });

  testWidgets('the picture runs from the top edge across the window', (
    tester,
  ) async {
    await _open(tester);
    final picture = _picture(tester);
    expect((picture.left, picture.top, picture.width), (0, 0, 393));
    final title = tester.getRect(find.byType(NowPlayingTitleRow));
    expect(title.top, greaterThanOrEqualTo(picture.bottom + 8));
    expect(
      tester.getRect(find.byType(KGroundFade)).bottom,
      closeTo(picture.bottom, 1),
    );
    expect(find.byType(NowPlayingTitleRow).hitTestable(), findsOneWidget);
    expect(find.byIcon(KIcons.moreVert).hitTestable(), findsOneWidget);
  });

  testWidgets('the square cover keeps its place under the status bar', (
    tester,
  ) async {
    await _open(tester, kind: NowPlayingCoverKind.square);
    expect(_picture(tester).top, greaterThan(_bar));
    expect(find.byType(KGroundFade), findsNothing);
    expect(_icons(tester), isNull);
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('text ×$scale stays under the picture', (tester) async {
      await _open(tester, textScale: scale);
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byType(NowPlayingTitleRow)).top,
        greaterThanOrEqualTo(_picture(tester).bottom + 8),
      );
    });
  }

  for (final size in [const Size(800, 360), const Size(660, 360)]) {
    testWidgets('a low window $size scrolls the picture', (tester) async {
      await _open(tester, size: size);
      expect(tester.takeException(), isNull);
      final picture = _picture(tester);
      expect((picture.width, picture.height), (420.0, 188.0));
      expect(picture.center.dx, size.width / 2);
      // The bar's icons are over the ground at the sides.
      expect(_icons(tester), isNull);
      expect(find.byType(KStatusScrim), findsNothing);
    });
  }

  testWidgets('the cover still collapses the page, by name and by a pull', (
    tester,
  ) async {
    final host = await _open(tester);
    expect(
      tester.getSemantics(find.byType(NowPlayingCover)),
      isSemantics(label: 'Minimise', isButton: true, hasTapAction: true),
    );
    await tester.dragFrom(const Offset(200, 120), const Offset(0, 600));
    await settlePanel(tester);
    expect(host.container.read(nowPlayingPanelProvider).open, isFalse);
    await tester.pumpAndSettle();
    expect(_icons(tester), isNull);
  });

  testWidgets('the bar\'s icons follow the top of the picture', (tester) async {
    final host = await _open(tester);
    expect(_icons(tester), Brightness.light);
    host.container.read(_top.notifier).set(Colors.white);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(_icons(tester), Brightness.dark);
  });

  testWidgets(
    'the bar keeps the picture\'s icons under what leaves it in view, '
    'not under a full height sheet or the queue',
    (tester) async {
      final host = await _open(tester);
      Brightness? system() => SystemChrome.latestStyle?.statusBarIconBrightness;
      Future<void> under(Future<void> Function() show, Brightness want) async {
        unawaited(show());
        await tester.pumpAndSettle();
        expect(system(), want);
        // Where the sheet or dialog leaves the picture in view, the page
        // still asks for its own.
        if (want == Brightness.light) expect(_icons(tester), want);
        Navigator.of(tester.element(find.text('over'))).pop();
        await tester.pumpAndSettle();
        expect(system(), Brightness.light);
      }

      final context = tester.element(find.byType(NowPlayingCover));
      expect(system(), Brightness.light);
      await under(
        () => showDialog<void>(
          context: context,
          builder: (_) => const Text('over'),
        ),
        Brightness.light,
      );
      await under(
        () => showKSheet<void>(context, builder: (_) => const Text('over')),
        Brightness.light,
      );
      await under(
        () => showKSheet<void>(
          context,
          fixedHeight: true,
          maxHeightFraction: 1,
          builder: (_) => const Text('over'),
        ),
        // The light theme's own icons.
        Brightness.dark,
      );
      host.container.read(nowPlayingPanelProvider.notifier).openQueue();
      await tester.pump();
      await settlePanel(tester, maxFrames: 120);
      await settleIo(tester);
      expect(_icons(tester), isNull);
    },
  );

  testWidgets('the bar switches when the panel is half open', (tester) async {
    await _open(tester);
    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(0, 40));
    await g.moveBy(const Offset(0, 200));
    await tester.pump();
    final state = panelState(tester);
    expect(state.value, inExclusiveRange(0.5, 1));
    expect(_icons(tester), Brightness.light);
    await g.moveBy(const Offset(0, 420));
    await tester.pump();
    expect(state.value, lessThan(0.5));
    expect(_icons(tester), isNull);
    await g.moveBy(const Offset(0, -640));
    await g.up();
    await settlePanel(tester);
  });

  testWidgets('a song change with the panel half open keeps the bar right', (
    tester,
  ) async {
    final host = await _open(tester);
    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(0, 40));
    await g.moveBy(const Offset(0, 200));
    await tester.pump();
    host.container.read(_top.notifier).set(Colors.white);
    await host.run(tester, host.h.c.next);
    await settleIo(tester);
    await tester.pump();
    expect(panelState(tester).value, inExclusiveRange(0.5, 1));
    expect(_icons(tester), Brightness.dark);
    await g.moveBy(const Offset(0, -240));
    await g.up();
    await settlePanel(tester);
  });

  testWidgets('reduced motion cross fades the whole pictures in place', (
    tester,
  ) async {
    await _open(tester, reduceMotion: true);
    final picture = _picture(tester);
    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(-150, 0));
    await tester.pump();
    expect(_picture(tester), picture);
    await g.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('the fade stands still while the picture slides', (tester) async {
    await _open(tester, reduceMotion: false);
    final fade = tester.getRect(find.byType(KGroundFade));
    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(-150, 0));
    await tester.pump();
    expect(tester.getRect(find.byType(KGroundFade)), fade);
    await g.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('the lyrics side covers the picture and keeps its text clear', (
    tester,
  ) async {
    final host = await _open(tester, place: LyricsNowPlayingPlace.cover);
    host.container.read(lyricsCoverSideProvider.notifier).turn();
    await tester.pump(const Duration(seconds: 1));
    final picture = _picture(tester);
    expect(tester.getRect(find.byType(NowPlayingCoverSides)), picture);
    final lyrics = tester.getRect(
      find.descendant(
        of: find.byType(NowPlayingCoverSides),
        matching: find.byType(Scrollable),
      ),
    );
    expect(lyrics.top, greaterThanOrEqualTo(_bar));
    expect(
      lyrics.bottom,
      lessThanOrEqualTo(picture.bottom - picture.height * 0.23 + 0.5),
    );
  });

  testWidgets('the cover flies to the whole picture and the fade comes late', (
    tester,
  ) async {
    await _open(tester);
    final picture = _picture(tester);
    collapsePlayer(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final flying = find.byType(StripCover);
    final faded = find.descendant(
      of: flying,
      matching: find.byType(ShaderMask),
    );
    // Leaving the page: from the picture's own rect, with its fade.
    expect(tester.getRect(flying).top, closeTo(picture.top, 40));
    expect(faded, findsOneWidget);
    var steps = 0;
    while (panelState(tester).value > 0.5 && steps++ < 60) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(faded, findsNothing);
    await settlePanel(tester);
  });

  for (final width in [440.0, 600.0, 659.0]) {
    testWidgets('the icons follow the picture in a window $width wide', (
      tester,
    ) async {
      final host = await _open(tester, size: Size(width, 956));
      expect(_icons(tester), Brightness.light);
      expect(tester.getSize(find.byType(KStatusScrim)).width, 420);
      expect(
        tester.widget<KStatusScrim>(find.byType(KStatusScrim)).color,
        Colors.black,
      );
      host.container.read(_top.notifier).set(Colors.white);
      await tester.pumpAndSettle();
      expect(_icons(tester), Brightness.dark);
      expect(
        tester.widget<KStatusScrim>(find.byType(KStatusScrim)).color,
        Colors.white,
      );
    });
  }

  testWidgets('a window with room at the sides leaves the bar alone', (
    tester,
  ) async {
    await _open(tester, size: const Size(660, 956));
    expect(_icons(tester), isNull);
    expect(find.byType(KStatusScrim), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('a song with no cover takes the placeholder\'s icons, '
        '${brightness.name}', (tester) async {
      await _open(
        tester,
        readTop: false,
        brightness: ValueNotifier(brightness),
        overrides: [coverTopColorProvider.overrideWith((ref, id) => null)],
      );
      final art = tester.widget<TrackCover>(
        find
            .descendant(
              of: find.byType(CoverSwiper),
              matching: find.byType(TrackCover),
            )
            .first,
      );
      final fill = KCoverPlaceholderColors.of(art.art.seed, brightness).fill;
      expect(
        _icons(tester),
        ThemeData.estimateBrightnessForColor(fill) == Brightness.light
            ? Brightness.dark
            : Brightness.light,
      );
    });
  }

  testWidgets('the lyrics side of a white cover counts as dark at the top', (
    tester,
  ) async {
    final host = await _open(
      tester,
      place: LyricsNowPlayingPlace.cover,
      overrides: await _whiteCover(tester),
    );
    host.container.read(_top.notifier).set(Colors.white);
    await tester.pumpAndSettle();
    expect(_icons(tester), Brightness.dark);
    host.container.read(lyricsCoverSideProvider.notifier).turn();
    await tester.pump(const Duration(seconds: 1));
    await settleIo(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(_icons(tester), Brightness.light);
    expect(
      tester.widget<KStatusScrim>(find.byType(KStatusScrim)).color,
      Colors.black,
    );

    final lyrics = find.descendant(
      of: find.byType(NowPlayingCoverSides),
      matching: find.byType(Scrollable),
    );
    final scheme = Theme.of(tester.element(lyrics)).colorScheme;
    // Beside the text of the highest line.
    final top = tester.getRect(lyrics).top;
    final [ground] = await _pixels(tester, [Offset(6, top + 2)]);
    Color over(double alpha) =>
        Color.alphaBlend(scheme.onSurface.withValues(alpha: alpha), ground);
    expect(_contrast(over(1), ground), greaterThanOrEqualTo(4.5));
    expect(_contrast(over(0.55), ground), greaterThanOrEqualTo(3));

    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(-150, 0));
    await tester.pump();
    await tester.pump();
    expect(_icons(tester), Brightness.light);
    await g.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('the shade of the last frame of the flight is the page\'s', (
    tester,
  ) async {
    await _open(tester);
    const points = [Offset(4, 4), Offset(196, 4), Offset(300, 30)];
    final rest = await _pixels(tester, points);
    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(0, 40));
    await g.moveBy(const Offset(0, -2));
    await tester.pump();
    await settleIo(tester);
    expect(find.byType(StripCover), findsOneWidget);
    expect(panelState(tester).value, greaterThan(0.99));
    final flying = await _pixels(tester, points);
    for (var i = 0; i < points.length; i++) {
      expect(_channels(flying[i], rest[i]), lessThan(6), reason: '$points $i');
    }
    await g.up();
    await settlePanel(tester);
  });

  testWidgets('the shade goes early on the way to the queue and the mini '
      'player', (tester) async {
    final host = await _open(tester);
    final shade = find.descendant(
      of: find.byType(StripCover),
      matching: find.byType(KStatusScrim),
    );
    host.container.read(nowPlayingPanelProvider.notifier).openQueue();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(shade, findsOneWidget);
    var steps = 0;
    while (panelState(tester).value < 1.5 && steps++ < 60) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(shade, findsNothing);
    await settlePanel(tester, maxFrames: 120);
    await settleIo(tester);
  });

  testWidgets('the flying cover starts with the picture\'s square corners', (
    tester,
  ) async {
    await _open(tester);
    collapsePlayer(tester);
    await tester.pump();
    final radius = tester
        .widgetList<TrackCover>(
          find.descendant(
            of: find.byType(StripCover),
            matching: find.byType(TrackCover),
          ),
        )
        .first
        .radius!;
    // Still the page's corners in the first frame.
    expect(radius.topLeft.x, lessThan(0.5));
    await settlePanel(tester);
  });

  testWidgets('the cover sliding in has square corners too', (tester) async {
    await _open(tester);
    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(-150, 0));
    await tester.pump();
    final covers = tester.widgetList<TrackCover>(
      find.descendant(
        of: find.byType(CoverSwiper),
        matching: find.byType(TrackCover),
      ),
    );
    expect(covers.length, greaterThan(1));
    for (final cover in covers) {
      expect(cover.radius, BorderRadius.zero);
    }
    await g.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('a slow drag is measured against the picture\'s width', (
    tester,
  ) async {
    final host = await _open(tester);
    Future<int?> drag(double dx, int current) async {
      await tester.runAsync(() async {
        final g = await tester.startGesture(const Offset(300, 120));
        await g.moveBy(Offset(dx, 0), timeStamp: const Duration(seconds: 1));
        await g.up(timeStamp: const Duration(seconds: 2));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await until(
          () => host.h.c.queueState.current == current,
          what: 'queue position $current',
        );
        // A skip that should not happen is queued by now; this waits for it.
        await host.h.settle();
      });
      await tester.pumpAndSettle();
      await settleIo(tester);
      return host.h.c.queueState.current;
    }

    // 23 % of the 393 dp picture, more than 25 % of the square cover.
    expect(await drag(-90, 0), 0);
    expect(await drag(-118, 1), 1);
  });

  testWidgets('a scrolled page brings its ground behind the bar and gives the '
      'icons back', (tester) async {
    await _open(tester, size: const Size(360, 420), textScale: 2);
    expect(_icons(tester), Brightness.light);
    final ground = find.byWidgetPredicate((w) => w is KGroundFade && w.solid);
    expect(ground, findsNothing);
    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(MobileNowPlaying),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(tester.getRect(ground), const Rect.fromLTWH(0, 0, 360, _bar));
    expect(_icons(tester), isNull);
  });
}
