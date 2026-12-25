import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/platform/state/system_audio_provider.dart';
import 'package:hilody/src/playback/state/playback_settings_providers.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/playback/ui/sound/now_playing_sound_bar.dart';
import 'package:hilody/src/playback/ui/sound/sound_sheet.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_controls.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/ui_host.dart';
import '../../../playback/ui/sound/sound_test_host.dart'
    show RecordingSystemAudio;
import '../../../shell/support/player_panel_harness.dart';
import '../support/lyrics_block.dart';

Future<UiHost> _open(
  WidgetTester tester, {
  required Size size,
  (double, double) bars = (24, 24),
  double textScale = 1,
  RecordingSystemAudio? audio,
}) async {
  tester.view.padding = FakeViewPadding(top: bars.$1, bottom: bars.$2);
  tester.view.viewPadding = FakeViewPadding(top: bars.$1, bottom: bars.$2);
  addTearDown(tester.view.resetViewPadding);
  final host = await pumpPlayerPanel(
    tester,
    shellBody: const Center(child: Text('home page')),
    overrides: [
      if (audio != null) systemAudioProvider.overrideWithValue(audio),
    ],
    size: size,
    textScale: textScale,
  );
  await openNowPlaying(tester);
  await tester.pump(const Duration(seconds: 1));
  return host;
}

Rect _bar(WidgetTester tester) =>
    tester.getRect(find.byType(NowPlayingSoundBar));

Rect _deck(WidgetTester tester) => tester.getRect(find.byType(NowPlayingDeck));

Rect _cover(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byType(NowPlayingCoverBox),
        matching: find.byType(ClipRRect),
      )
      .first,
);

ScrollPosition _page(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

bool _hasLine(WidgetTester tester) =>
    find.byType(NowPlayingLyricLine).evaluate().isNotEmpty;

Future<void> _resize(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  await tester.pump();
}

void main() {
  for (final (mode, size) in [
    ('line', const Size(390, 844)),
    ('card', const Size(360, 640)),
  ]) {
    group('with the $mode', () {
      testWidgets('the bar stands between the controls and the deck, 12 '
          'outside their column', (tester) async {
        await _open(tester, size: size);
        expect(
          find.byType(NowPlayingLyricLine).evaluate().isNotEmpty,
          mode == 'line',
        );
        final play = tester.getRect(find.byType(PlayPauseButton));
        final bar = _bar(tester);
        final deck = _deck(tester);
        expect(bar.top, play.bottom + 8);
        expect(bar.height, closeTo(48, 0.001));
        expect(deck.top, greaterThanOrEqualTo(bar.bottom + 8));
        final column = tester.getRect(find.byType(NowPlayingSeekControls));
        expect(bar.left, column.left - 12);
        expect(bar.right, column.right + 12);
        expect(column.left, 24);
      });

      testWidgets('a tap in the 12 dp outside the column reaches the speaker', (
        tester,
      ) async {
        final host = await _open(tester, size: size);
        await host.run(tester, () => host.h.c.setVolume(40));
        final bar = _bar(tester);
        await host.tap(tester, find.byType(NowPlayingSoundBar).hitTestable());
        // The centre of the bar is the strip: a tap there changes nothing.
        expect(host.container.read(volumeSettingProvider), 40);
        await tester.runAsync(() async {
          await tester.tapAt(Offset(bar.left + 3, bar.center.dy));
          await host.h.settle();
        });
        await tester.pump();
        expect(host.container.read(volumeSettingProvider), 0, reason: 'muted');
      });

      testWidgets('a sideways drag on the strip moves neither the cover nor '
          'the page', (tester) async {
        final host = await _open(tester, size: size);
        await host.run(tester, () => host.h.c.setVolume(40));
        final entry = host.h.c.queueState.current;
        final strip = tester.getRect(find.byType(KSlider));
        final top = tester.getTopLeft(find.byType(NowPlayingCover));
        await tester.runAsync(() async {
          final g = await tester.startGesture(strip.center);
          for (var i = 0; i < 40; i++) {
            await g.moveBy(const Offset(-4, 0));
          }
          await host.h.settle();
          await g.up();
          await host.h.settle();
        });
        await tester.pump(const Duration(seconds: 1));
        expect(host.container.read(volumeSettingProvider), lessThan(40));
        expect(host.h.c.queueState.current, entry, reason: 'no cover swipe');
        expect(find.byType(MobileNowPlaying), findsOneWidget);
        expect(tester.getTopLeft(find.byType(NowPlayingCover)), top);
        expect(_page(tester).pixels, 0);
      });
    });
  }

  testWidgets('the cover swiper measures the cover it draws', (tester) async {
    await _open(tester, size: const Size(360, 640));
    final swiper = tester.widget<CoverSwiper>(find.byType(CoverSwiper));
    expect(
      NowPlayingCoverBox.sideWithin(360, swiper.heightBudget),
      _cover(tester).width,
    );
  });

  for (final size in [const Size(360, 470), const Size(800, 1280)]) {
    for (final (name, step) in [
      ('down', const Offset(1, 4)),
      ('up', const Offset(1, -4)),
      ('diagonal', const Offset(2, 2.4)),
    ]) {
      testWidgets('a swipe $name from the strip at $size keeps the volume', (
        tester,
      ) async {
        final host = await _open(tester, size: size, bars: (0, 0));
        final page = _page(tester);
        final fits = size.width == 800;
        expect(page.maxScrollExtent, fits ? 0 : greaterThan(0));
        if (name == 'down') {
          page.jumpTo(page.maxScrollExtent);
          await tester.pump();
        }
        final start = page.pixels;
        await host.run(tester, () => host.h.c.setVolume(40));
        final strip = tester.getRect(find.byType(KSlider));
        await tester.runAsync(() async {
          final g = await tester.startGesture(strip.center);
          for (var i = 0; i < 30; i++) {
            await g.moveBy(step);
          }
          await host.h.settle();
          await g.up();
          await host.h.settle();
        });
        await tester.pump();
        expect(host.container.read(volumeSettingProvider), 40);
        if (fits) {
          expect(page.pixels, 0);
        } else if (name != 'diagonal') {
          expect(
            page.pixels,
            name == 'down' ? lessThan(start) : greaterThan(start),
          );
        }
        await settlePanel(tester);
      });
    }
  }

  testWidgets('a vertical drag from the strip scrolls the page', (
    tester,
  ) async {
    final host = await _open(tester, size: const Size(360, 470));
    await host.run(tester, () => host.h.c.setVolume(40));
    expect(_page(tester).maxScrollExtent, greaterThan(0));
    await tester.drag(find.byType(KSlider), const Offset(0, -150));
    await tester.pump();
    await settlePanel(tester);
    expect(_page(tester).pixels, greaterThan(100));
    expect(host.container.read(volumeSettingProvider), 40);
  });

  testWidgets('the bar opens the sound sheet from the page', (tester) async {
    await _open(tester, size: const Size(390, 844));
    await tester.tap(
      find.descendant(
        of: find.byType(NowPlayingSoundBar),
        matching: find.byIcon(KIcons.customise),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SoundSheet), findsOneWidget);
  });

  group('on every system', () {
    for (final platform in [
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.linux,
    ]) {
      testWidgets('the bar is there on $platform and nothing is locked', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          await _open(
            tester,
            size: const Size(390, 844),
            audio: platform == TargetPlatform.android
                ? RecordingSystemAudio()
                : null,
          );
          expect(find.byType(NowPlayingSoundBar), findsOneWidget);
          expect(tester.takeException(), isNull);
          expect(
            tester.widget<KSlider>(find.byType(KSlider)).onChanged,
            isNotNull,
          );
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  });

  group('the sung line needs the cover to keep 192 with the bar counted', () {
    for (final (width, scale) in [(393.0, 1.0), (360.0, 1.0), (393.0, 1.3)]) {
      testWidgets('$width wide, text ×$scale: the first height with a line', (
        tester,
      ) async {
        await _open(tester, size: Size(width, 700), textScale: scale);
        // The first window height, in whole dp, that shows the line.
        var low = 560.0;
        var high = 1100.0;
        await _resize(tester, Size(width, high));
        expect(_hasLine(tester), isTrue, reason: 'tall window');
        await _resize(tester, Size(width, low));
        expect(_hasLine(tester), isFalse, reason: 'low window');
        while (high - low > 1) {
          final mid = ((low + high) / 2).floorToDouble();
          await _resize(tester, Size(width, mid));
          if (_hasLine(tester)) {
            high = mid;
          } else {
            low = mid;
          }
        }
        // Just above: the line, the cover keeps 192 over the deck.
        await _resize(tester, Size(width, high));
        expect(_hasLine(tester), isTrue);
        expect(lyricsDeck(), findsNothing);
        expect(_cover(tester).width, inInclusiveRange(192, 193));
        expect(_page(tester).maxScrollExtent, 0);
        expect(_bar(tester).bottom, lessThanOrEqualTo(_deck(tester).top));
        expect(_deck(tester).bottom, high);
        // One dp lower: the lyrics go to the deck, and the page still fits.
        await _resize(tester, Size(width, low));
        expect(_hasLine(tester), isFalse);
        expect(lyricsDeck(), findsOneWidget);
        expect(_page(tester).maxScrollExtent, 0);
        expect(tester.takeException(), isNull);
        // A row that shrank let go of its queries: their zero timers.
        await tester.pump(const Duration(milliseconds: 1));
      });
    }
  });

  group('window sizes', () {
    testWidgets('360 x 640: the deck is pinned over the home bar, cover 199', (
      tester,
    ) async {
      await _open(tester, size: const Size(360, 640));
      expect(_cover(tester).width, 199);
      expect(_deck(tester).bottom, 640);
      expect(_deck(tester).height, 73 + 24);
      expect(lyricsDeck(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('412 x 915: the cover gives to the card and the sound bar '
        'stays visible', (tester) async {
      await _open(tester, size: const Size(412, 915));
      expect(_hasLine(tester), isTrue);
      expect(_cover(tester).width, 326);
      expect(_bar(tester).bottom, lessThanOrEqualTo(915 - 24));
      expect(_page(tester).maxScrollExtent, closeTo(0, .001));
    });

    testWidgets('360 x 800 with gesture bars: the line and a cover of 263', (
      tester,
    ) async {
      await _open(tester, size: const Size(360, 800));
      expect(_hasLine(tester), isTrue);
      expect(_cover(tester).width, 263);
      expect(_bar(tester).bottom, lessThanOrEqualTo(_deck(tester).top));
      expect(_deck(tester).bottom, 800);
      expect(tester.takeException(), isNull);
    });

    testWidgets('200 % text: the bar keeps its size and shows the speed icon', (
      tester,
    ) async {
      final host = await _open(
        tester,
        size: const Size(390, 844),
        textScale: 2,
      );
      await host.run(tester, () => host.h.c.setSpeed(1.25));
      expect(_bar(tester).height, 48);
      expect(find.byIcon(KIcons.speed), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('landscape: the bar is there and the page scrolls', (
      tester,
    ) async {
      await _open(tester, size: const Size(800, 360), bars: (24, 0));
      expect(find.byType(NowPlayingSoundBar), findsOneWidget);
      expect(_page(tester).maxScrollExtent, greaterThan(0));
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });
}
