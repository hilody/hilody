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
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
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

/// [plainCover]: every song has a cover file of that color, drawn on return.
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
  Color? plainCover,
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
      if (plainCover != null) ...await _plainCover(tester, plainCover),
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
  if (plainCover != null) {
    // The cover is read from disk, which takes as long as it takes.
    await pumpUntil(tester, () {
      final images = tester.widgetList<RawImage>(
        find.descendant(
          of: find
              .descendant(
                of: find.byType(CoverSwiper),
                matching: find.byType(TrackCover),
              )
              .first,
          matching: find.byType(RawImage),
        ),
      );
      return images.isNotEmpty && images.every((i) => i.image != null);
    }, what: 'the cover');
  }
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

/// The square cover kind, in full.
void _expectSquare(WidgetTester tester) {
  expect(_picture(tester).width, _picture(tester).height);
  expect(_picture(tester).top, greaterThan(_bar));
  expect(find.byType(KGroundFade), findsNothing);
  expect(find.byType(KStatusScrim), findsNothing);
  expect(_icons(tester), isNull);
}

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

/// Overrides under which every song has a plain [color] cover on disk.
Future<List<Override>> _plainCover(WidgetTester tester, Color color) async {
  const key = 'ab/0123456789abcdef0123456789abcdef';
  final cache = Directory.systemTemp.createTempSync('bleed_cover');
  addTearDown(() => cache.deleteSync(recursive: true));
  await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(color, BlendMode.src);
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
    'the bar keeps the picture\'s icons under every sheet and dialog, '
    'not under the queue',
    (tester) async {
      final host = await _open(tester);
      Brightness? system() => SystemChrome.latestStyle?.statusBarIconBrightness;
      Future<void> under(Future<void> Function() show, Brightness want) async {
        unawaited(show());
        await tester.pumpAndSettle();
        expect(system(), want);
        expect(_icons(tester), want);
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
        // It stops under the status bar, so the picture is still behind it.
        Brightness.light,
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

  for (final width in [440.0, 600.0, 800.0]) {
    testWidgets('the icons follow the picture in a window $width wide', (
      tester,
    ) async {
      final host = await _open(tester, size: Size(width, 956));
      expect(_icons(tester), Brightness.light);
      expect(tester.getSize(find.byType(KStatusScrim)).width, width);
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
      plainCover: Colors.white,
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

    collapsePlayer(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      tester
          .widget<KStatusScrim>(
            find.descendant(
              of: find.byType(StripCover),
              matching: find.byType(KStatusScrim),
            ),
          )
          .color,
      Colors.black,
    );
    await settlePanel(tester);
    await openNowPlaying(tester);
    await settleIo(tester);
    await tester.pump(const Duration(seconds: 1));

    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(-150, 0));
    await tester.pump();
    await tester.pump();
    expect(_icons(tester), Brightness.light);
    await g.cancel();
    await tester.pumpAndSettle();
  });

  for (final size in [const Size(393, 873), const Size(800, 1280)]) {
    for (final toQueue in [false, true]) {
      testWidgets('the last frame of the flight to the '
          '${toQueue ? 'queue' : 'mini player'} is the page at rest, $size', (
        tester,
      ) async {
        final host = await _open(tester, size: size, plainCover: Colors.black);
        final height = _picture(tester).height;
        // Under the bar, and where the fade covers 10 % and 90 %.
        final points = [
          const Offset(4, 4),
          Offset(size.width / 2, 4),
          Offset(size.width - 90, 30),
          Offset(size.width / 2, (height * 0.81).floorToDouble()),
          Offset(size.width / 2, (height * 0.96).floorToDouble()),
        ];
        final rest = await _pixels(tester, points);
        TestGesture? g;
        if (toQueue) {
          host.container.read(nowPlayingPanelProvider.notifier).openQueue();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 4));
        } else {
          g = await tester.startGesture(const Offset(200, 120));
          await g.moveBy(const Offset(0, 40));
          await g.moveBy(const Offset(0, -2));
          await tester.pump();
        }
        await settleIo(tester);
        expect(find.byType(StripCover), findsOneWidget);
        expect(panelState(tester).value, closeTo(1, 0.01));
        final flying = await _pixels(tester, points);
        for (var i = 0; i < points.length; i++) {
          expect(
            _channels(flying[i], rest[i]),
            lessThan(6),
            reason: '${points[i]}: ${flying[i]} against ${rest[i]}',
          );
        }
        await g?.up();
        await settlePanel(tester, maxFrames: 120);
        await settleIo(tester);
      });
    }
  }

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
    final strengths = <double>[];
    var steps = 0;
    while (panelState(tester).value < 1.5 && steps++ < 60) {
      strengths.addAll(
        tester.widgetList<KStatusScrim>(shade).map((s) => s.strength),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    // It goes over the first of the way, not at once.
    expect(strengths, contains(inExclusiveRange(0.05, 0.95)));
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

  for (final (size, short, long) in [
    // 23 % of the 393 dp picture, more than 25 % of the square cover; 30 %.
    (const Size(393, 873), -90.0, -118.0),
    // 24 % of the 800 dp picture, far past 25 % of 420; 26 %.
    (const Size(800, 1280), -192.0, -210.0),
  ]) {
    testWidgets('a slow drag is measured against the picture\'s width, $size', (
      tester,
    ) async {
      final host = await _open(tester, size: size);
      Future<void> drag(double dx) async {
        final g = await tester.startGesture(Offset(size.width - 90, 120));
        await g.moveBy(Offset(dx, 0), timeStamp: const Duration(seconds: 1));
        await g.up(timeStamp: const Duration(seconds: 2));
        await tester.pump();
      }

      // Past the slide and well past its timer on the fake clock, so a skip
      // sent late is sent too.
      await drag(short);
      await tester.pump(const Duration(seconds: 1));
      await settleIo(tester, rounds: 10);
      expect(host.h.c.queueState.current, 0);
      await tester.runAsync(() async {
        await drag(long);
        await tester.pump(const Duration(milliseconds: 200));
        await until(
          () => host.h.c.queueState.current == 1,
          what: 'the next song',
        );
      });
      await tester.pumpAndSettle();
      // A skip on the fake clock hangs the end of the test when it is red.
    }, timeout: const Timeout(Duration(minutes: 1)));
  }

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

  for (final size in [
    const Size(600, 960),
    const Size(800, 1280),
    const Size(430, 932),
  ]) {
    for (final cover in [Colors.black, Colors.white]) {
      final name = cover == Colors.black ? 'black' : 'white';
      testWidgets('an upright window $size draws a $name cover from edge to '
          'edge', (tester) async {
        final host = await _open(tester, size: size, plainCover: cover);
        host.container.read(_top.notifier).set(cover);
        await tester.pumpAndSettle();
        final picture = _picture(tester);
        expect((picture.left, picture.top, picture.width), (0, 0, size.width));
        expect(
          picture.height,
          lessThanOrEqualTo(math.max(size.width * 0.99, size.height * 0.63)),
        );
        expect(picture.height, greaterThan(size.height * 0.4));
        for (final below in [
          find.byType(NowPlayingTitleRow),
          find.byIcon(KIcons.heart),
          find.byType(PlaybackWaveformSeekBar),
          find.byType(PlayPauseButton),
          find.byType(NowPlayingDeck),
        ]) {
          final one = below.hitTestable();
          expect(one, findsOneWidget, reason: '$below');
          expect(tester.getRect(one).top, greaterThan(picture.bottom));
          expect(tester.getRect(one).bottom, lessThanOrEqualTo(size.height));
        }
        final ink = _icons(tester) == Brightness.light
            ? Colors.white
            : Colors.black;
        // Under the clock, and under the status icons.
        for (final color in await _pixels(tester, [
          for (final x in [20.0, 60.0, size.width - 80, size.width - 20])
            for (final y in [4.0, 12.0, 20.0]) Offset(x, y),
        ])) {
          expect(_contrast(ink, color), greaterThanOrEqualTo(3));
        }
      });
    }
  }

  testWidgets('a picture 800 wide at 2x is decoded once, the same for the '
      'page and the flight', (tester) async {
    await _open(tester, size: const Size(800, 1280), plainCover: Colors.white);
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(1600, 2560);
    tester.view.viewPadding = const FakeViewPadding(top: _bar * 2);
    tester.view.padding = const FakeViewPadding(top: _bar * 2);
    await tester.pumpAndSettle();
    Set<int?> widths(Finder of) => {
      for (final image in tester.widgetList<Image>(
        find.descendant(of: of, matching: find.byType(Image)),
      ))
        if (image.image case final ResizeImage resize
            when '${resize.imageProvider}'.contains('full'))
          resize.width,
    };
    final page = widths(find.byType(CoverSwiper));
    expect(page, {1600});
    collapsePlayer(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(widths(find.byType(StripCover)), contains(1600));
    await settlePanel(tester);
  });

  for (final size in [const Size(640, 360), const Size(800, 360)]) {
    testWidgets('a window $size draws the full bleed kind as the square', (
      tester,
    ) async {
      await _open(tester, size: size, kind: NowPlayingCoverKind.square);
      final square = _picture(tester);
      await tester.pumpWidget(const SizedBox());
      await _open(tester, size: size);
      _expectSquare(tester);
      expect(_picture(tester), square);
    });
  }

  testWidgets('turning the window turns the picture into the square and back', (
    tester,
  ) async {
    final host = await _open(tester, place: LyricsNowPlayingPlace.cover);
    host.container.read(lyricsCoverSideProvider.notifier).turn();
    await tester.pump(const Duration(seconds: 1));
    Future<void> turn(Size size) async {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      await settleIo(tester);
    }

    await turn(const Size(900, 873));
    expect(tester.takeException(), isNull);
    _expectSquare(tester);
    expect(tester.getSize(find.byType(NowPlayingCoverSides)).aspectRatio, 1);
    await turn(const Size(393, 873));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(NowPlayingCoverSides)).width, 393);
    expect(_icons(tester), Brightness.light);
    expect(find.byType(KGroundFade), findsOneWidget);
  });

  testWidgets('turning the window during a flight', (tester) async {
    final host = await _open(tester);
    final faded = find.descendant(
      of: find.byType(StripCover),
      matching: find.byType(ShaderMask),
    );
    Future<void> flyOff() async {
      collapsePlayer(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(find.byType(StripCover), findsOneWidget);
    }

    // A new size ends the flight where it was going.
    Future<void> turnAndOpen(Size size) async {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      await settleIo(tester);
      expect(tester.takeException(), isNull);
      if (!host.container.read(nowPlayingPanelProvider).open) {
        await openNowPlaying(tester);
        await tester.pumpAndSettle();
      }
    }

    await flyOff();
    expect(faded, findsOneWidget);
    await turnAndOpen(const Size(900, 873));
    _expectSquare(tester);
    await flyOff();
    expect(faded, findsNothing);
    await turnAndOpen(const Size(393, 873));
    expect(_picture(tester).width, 393);
    expect(_icons(tester), Brightness.light);
    await flyOff();
    expect(faded, findsOneWidget);
    await settlePanel(tester);
  });

  testWidgets('a page turned while scrolled asks for the picture\'s icons '
      'again', (tester) async {
    await _open(tester, size: const Size(360, 420), textScale: 2);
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
    expect(_icons(tester), isNull);
    tester.view.physicalSize = const Size(873, 393);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(393, 873);
    await tester.pumpAndSettle();
    expect(_icons(tester), Brightness.light);
  });
}
