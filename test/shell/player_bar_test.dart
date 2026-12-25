import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/state/play_failure_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/media/domain/cover_colors.dart';
import 'package:hilody/src/playback/state/playback_settings_providers.dart';
import 'package:hilody/src/playback/state/sleep_timer_provider.dart';
import 'package:hilody/src/playback/state/playing_cover_colors.dart';
import 'package:hilody/src/playback/ui/transport_buttons.dart';
import 'package:hilody/src/playback/ui/volume_control.dart';
import 'package:hilody/src/screens/now_playing/ui/favorite_button.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/shell/state/right_panel.dart';
import 'package:hilody/src/shell/ui/player_bar.dart';
import 'package:hilody/src/screens/settings/state/app_color_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../support/async_settle.dart';
import '../support/app_color_tint.dart';
import '../playback/ui/sound/sound_test_host.dart' show watchDesktopSilence;
import '../support/icon_button_finders.dart';
import '../playback/support/ui_host.dart';
import '../playback/ui/sleep_timer/sleep_timer_modal_host.dart';

Widget get _bar =>
    const Align(alignment: Alignment.bottomCenter, child: PlayerBar());

Future<UiHost> _pump(WidgetTester tester, double width) =>
    pumpWithPlayer(tester, _bar, size: Size(width, 700));

void main() {
  testWidgets('full layout at 1280: every control is there, 88 dp tall', (
    tester,
  ) async {
    await _pump(tester, 1280);
    expect(tester.getSize(find.byType(PlayerBar)).height, 88);
    expect(find.byType(FavoriteButton), findsOneWidget);
    expect(find.byType(ShuffleButton), findsOneWidget);
    expect(find.byType(RepeatButton), findsOneWidget);
    expect(find.byType(VolumeControl), findsOneWidget);
    expect(find.byType(KSeekBar), findsOneWidget);
    expect(byIconButton('Lyrics'), findsOneWidget);
    expect(byAnyIconButton('Queue'), findsOneWidget);
    expect(find.byTooltip('Open Now Playing'), findsWidgets);
  });

  testWidgets(
    'changing speed leaves the player bar with just its volume control',
    (tester) async {
      final host = await _pump(tester, 1280);
      await host.run(tester, () => host.h.c.setSpeed(1.25));
      expect(host.container.read(speedProvider), 1.25);
      expect(find.byIcon(KIcons.speed), findsNothing);
      expect(find.text('1.25×'), findsNothing);
      expect(find.byType(VolumeControl), findsOneWidget);
    },
  );

  testWidgets('Previous and Next keep the quiet colour in the player bar', (
    tester,
  ) async {
    await _pump(tester, 1280);
    final scheme = Theme.of(tester.element(find.byType(PlayerBar))).colorScheme;
    expect(
      glyphColorOf(tester, byIconButton('Previous')),
      scheme.onSurfaceVariant,
    );
    expect(glyphColorOf(tester, byIconButton('Next')), scheme.onSurfaceVariant);
  });

  group('sleep timer entry', () {
    Future<FakeSleepTimer> pumpBar(WidgetTester tester, double width) async {
      final host = await pumpWithPlayer(
        tester,
        _bar,
        size: Size(width, 700),
        overrides: [
          sleepTimerProvider.overrideWith(FakeSleepTimer.new),
          ...sleepEstimates(),
        ],
      );
      return host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer;
    }

    testWidgets('off: an enabled icon that says it sets a timer', (
      tester,
    ) async {
      await pumpBar(tester, 1280);
      final button = iconButtonAround(tester, find.byIcon(KIcons.sleepTimer));
      expect(button.enabled, isTrue);
      expect(button.tooltip, 'Sleep timer');
      expect(find.byType(KPill), findsNothing);
    });

    testWidgets('running: the icon gives way to a pill with the time left', (
      tester,
    ) async {
      final timer = await pumpBar(tester, 1280);
      timer.set(runningMinutes());
      await tester.pump();
      expect(find.byIcon(KIcons.sleepTimer), findsNothing);
      final pill = tester.widget<KPill>(find.byType(KPill));
      expect(pill.label, '23:41');
      expect(pill.placement, KPillPlacement.playerBar);
      // Before the lyrics button, in the tools part.
      expect(
        tester.getCenter(find.byType(KPill)).dx,
        lessThan(tester.getCenter(byIconButton('Lyrics')).dx),
      );
    });

    testWidgets('1000 wide: the longest end-of-queue values do not overflow', (
      tester,
    ) async {
      final host = await pumpWithPlayer(
        tester,
        _bar,
        size: const Size(1000, 700),
        overrides: [
          sleepTimerProvider.overrideWith(FakeSleepTimer.new),
          ...sleepEstimates(queueTracks: 1234),
        ],
      );
      final timer =
          host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer;
      timer.set(runningEndOf(SleepTimerMode.endOfQueue));
      await tester.pump();
      expect(tester.widget<KPill>(find.byType(KPill)).label, '1234 tracks');
      expect(tester.takeException(), isNull);
    });

    testWidgets('under 1000 there is no entry at all', (tester) async {
      final timer = await pumpBar(tester, 999);
      timer.set(runningMinutes());
      await tester.pump();
      expect(find.byType(KPill), findsNothing);
      expect(find.byIcon(KIcons.sleepTimer), findsNothing);
    });
  });

  testWidgets('the heart sits right after the title text', (tester) async {
    await _pump(tester, 1280);
    final title = find.descendant(
      of: find.byType(PlayerBar),
      matching: find.text('T0'),
    );
    // Text edge to the 24 dp icon: the button's own 12 dp padding.
    final gap =
        tester.getCenter(find.byIcon(KIcons.heart)).dx -
        12 -
        tester.getTopRight(title).dx;
    expect(gap, inInclusiveRange(0, 16));
  });

  testWidgets('under 1000 the volume, sleep timer and heart go', (
    tester,
  ) async {
    await _pump(tester, 999);
    expect(find.byType(VolumeControl), findsNothing);
    expect(find.byIcon(KIcons.sleepTimer), findsNothing);
    expect(find.byType(FavoriteButton), findsNothing);
    expect(find.byType(ShuffleButton), findsOneWidget);
    expect(find.byType(RepeatButton), findsOneWidget);
    expect(byIconButton('Lyrics'), findsOneWidget);
  });

  testWidgets('under 760 shuffle and repeat go too', (tester) async {
    await _pump(tester, 759);
    expect(find.byType(ShuffleButton), findsNothing);
    expect(find.byType(RepeatButton), findsNothing);
    expect(byIconButton('Next'), findsOneWidget);
    expect(byIconButton('Previous'), findsOneWidget);
    expect(byAnyIconButton('Queue'), findsOneWidget);
  });

  testWidgets('a 200-character title ellipsizes at 760 without overflow', (
    tester,
  ) async {
    final host = await pumpWithPlayer(
      tester,
      _bar,
      size: const Size(760, 700),
      play: false,
    );
    final id = host.h.tracks.first.value;
    final title = 'T' * 200;
    await tester.runAsync(
      () => host.h.db.customStatement(
        "UPDATE tracks SET title = '$title' WHERE id = $id",
      ),
    );
    await tester.runAsync(() => host.h.play());
    await settleIo(tester);
    expect(tester.takeException(), isNull);
    final text = tester.widget<Text>(find.text(title));
    expect(text.overflow, TextOverflow.ellipsis);
  });

  testWidgets('Lyrics, cover and expand open Now Playing', (tester) async {
    final host = await _pump(tester, 1280);
    NowPlayingPanelState panel() =>
        host.container.read(nowPlayingPanelProvider);

    await tester.tap(byIconButton('Lyrics'));
    await tester.pump();
    expect(panel().open, isTrue);

    host.container.read(nowPlayingPanelProvider.notifier).close();
    await tester.tap(find.byTooltip('Open Now Playing').first);
    await tester.pump();
    expect(panel().open, isTrue);

    host.container.read(nowPlayingPanelProvider.notifier).close();
    await tester.tap(find.byIcon(KIcons.openFull));
    await tester.pump();
    expect(panel().open, isTrue);
  });

  testWidgets('Queue toggles the right panel and is tonal while it is open', (
    tester,
  ) async {
    final host = await _pump(tester, 1280);
    RightPanelKind kind() => host.container.read(rightPanelProvider);
    IconButtonState button() =>
        iconButtonAround(tester, find.byIcon(KIcons.queueMusic));

    expect(button().selected, isFalse);
    await tester.tap(byAnyIconButton('Queue'));
    await tester.pump();
    expect(kind(), RightPanelKind.queue);
    expect(button().selected, isTrue);
    expect(
      host.container.read(nowPlayingPanelProvider).open,
      isFalse,
      reason: 'the Queue button never opens Now Playing',
    );

    await tester.tap(byAnyIconButton('Queue'));
    await tester.pump();
    expect(kind(), RightPanelKind.closed);
    expect(button().selected, isFalse);
  });

  group('controls drive the player', () {
    testWidgets('Play/Pause, Next and Previous', (tester) async {
      final host = await _pump(tester, 1280);
      await host.tap(tester, byAnyIconButton('Pause'));
      expect(host.h.c.intent, PlayIntent.paused);
      await host.tap(tester, byIconButton('Next'));
      expect(host.h.c.queueState.currentItem?.trackId, host.h.tracks[1]);
      await host.tap(tester, byIconButton('Previous'));
      expect(host.h.c.queueState.currentItem?.trackId, host.h.tracks[0]);
    });

    testWidgets('Shuffle toggles on and off', (tester) async {
      final host = await _pump(tester, 1280);
      expect(host.container.read(shuffleSettingProvider), isFalse);
      await host.tap(tester, byIconButton('Shuffle'));
      expect(host.container.read(shuffleSettingProvider), isTrue);
      expect(find.byKey(KToggleIconButton.dotKey), findsOneWidget);
      await host.tap(tester, byIconButton('Shuffle'));
      expect(host.container.read(shuffleSettingProvider), isFalse);
    });

    testWidgets('Repeat: a tap steps the mode, a hold opens the menu', (
      tester,
    ) async {
      final host = await _pump(tester, 1280);
      RepeatMode mode() => host.container.read(repeatSettingProvider);
      expect(mode(), RepeatMode.off);
      await host.tap(tester, byIconButton('Stop at the end'));
      await tester.pumpAndSettle();
      expect(mode(), RepeatMode.all, reason: 'a tap steps, no menu');
      expect(find.byType(SelectionRow), findsNothing);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(RepeatButton)),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNWidgets(5));
      expect(mode(), RepeatMode.all, reason: 'the hold only opens it');
      await host.tap(tester, find.text('Repeat this song'));
      await tester.pumpAndSettle();
      expect(mode(), RepeatMode.one);
      expect(find.byIcon(KIcons.repeatOne), findsOneWidget);
      expect(byIconButton('Repeat this song'), findsOneWidget);
      expect(find.byType(SelectionRow), findsNothing);
    });

    testWidgets('mute sets volume 0 and unmute restores the level', (
      tester,
    ) async {
      final host = await _pump(tester, 1280);
      await watchDesktopSilence(tester, host);
      await host.run(tester, () => host.h.c.setVolume(40));
      expect(host.container.read(volumeSettingProvider), 40);
      await host.tap(tester, byIconButton('Mute'));
      expect(host.container.read(volumeSettingProvider), 0);
      expect(host.h.c.intent, PlayIntent.paused);
      await host.tap(tester, byIconButton('Unmute'));
      expect(host.container.read(volumeSettingProvider), 40);
    });

    testWidgets('the scroll wheel steps the volume by 5, from the level '
        'before a mute', (tester) async {
      final host = await _pump(tester, 1280);
      int volume() => host.container.read(volumeSettingProvider);
      final control = find.byType(VolumeControl);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      Future<void> scroll(double dy) async {
        await tester.runAsync(() async {
          await tester.sendEventToBinding(
            pointer.hover(tester.getCenter(control)),
          );
          await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
          await host.h.settle();
        });
        await tester.pump();
      }

      await host.run(tester, () => host.h.c.setVolume(40));
      await scroll(-20);
      expect(volume(), 45);
      await scroll(20);
      await scroll(20);
      expect(volume(), 35);

      await host.tap(tester, byIconButton('Mute'));
      expect(volume(), 0);
      await scroll(-20);
      expect(volume(), 40, reason: 'continues from 35, not from 0');
    });

    testWidgets('a drag that outlives its track does not seek the next one', (
      tester,
    ) async {
      final host = await _pump(tester, 1280);
      await host.run(
        tester,
        () async => host.h.engine.emit(
          EngineLoaded(host.h.loadedToken, const Duration(seconds: 100)),
        ),
      );

      final strip = tester.getRect(find.byType(KSeekBar));
      final drag = await tester.startGesture(
        Offset(strip.left + strip.width / 4, strip.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(40, 0));
      await tester.pump();

      // The engine moves on mid-drag; the new duration is not known yet.
      final nextToken = host.h.engine.nexts.last!.token;
      await host.run(
        tester,
        () async => host.h.engine.emit(EngineAdvanced(nextToken)),
      );
      await drag.moveBy(const Offset(40, 0));
      await tester.runAsync(() async {
        await drag.up();
        await host.h.settle();
      });
      await tester.pump();

      expect(
        host.h.engine.commands.where((c) => c.startsWith('seek:')),
        isEmpty,
      );

      // The strip is not stuck: the next drag on the new track seeks.
      await host.run(
        tester,
        () async => host.h.engine.emit(
          EngineLoaded(nextToken, const Duration(seconds: 200)),
        ),
      );
      final again = await tester.startGesture(
        Offset(strip.left + strip.width / 4, strip.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await again.moveBy(const Offset(40, 0));
      await tester.runAsync(() async {
        await again.up();
        await host.h.settle();
      });
      await tester.pump();
      expect(
        host.h.engine.commands.where((c) => c.startsWith('seek:')),
        hasLength(1),
      );
    });
  });

  group('cover tint', () {
    const colors = CoverColors(
      seed: 0xFFE63946,
      palette: [0xFFE63946, 0xFFFF7F11, 0xFFD90368],
    );
    final palette = [for (final c in colors.palette) Color(c)];

    Override cover(PlayingCoverColors value) =>
        playingCoverColorsProvider.overrideWithValue(value);

    /// The gradient the bar paints, after its colour tween has finished.
    Future<List<Color>> stopsOf(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 500));
      final gradients = tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byType(CoverTintBackground),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.gradient)
          .whereType<LinearGradient>();
      return gradients.single.colors;
    }

    ColorScheme schemeOf(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(PlayerBar))).colorScheme;

    /// Expected painted stops: the readable stops (padded by repeating the
    /// last one) with alpha multiplied by [strength].
    List<Color> expected(ColorScheme s, double strength) {
      final stops = readableGradientStops(
        palette,
        base: s.surfaceContainerLow,
        onSurface: s.onSurface,
        onSurfaceVariant: s.onSurfaceVariant,
        brightness: s.brightness,
      );
      return [
        for (var i = 0; i < maxGradientStops; i++)
          stops[i < stops.length ? i : stops.length - 1].withValues(
            alpha: stops[i < stops.length ? i : stops.length - 1].a * strength,
          ),
      ];
    }

    for (final withColours in [true, false]) {
      testWidgets('the top divider stays visible '
          '(${withColours ? 'with' : 'without'} colours)', (tester) async {
        final key = GlobalKey();
        await pumpWithPlayer(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(key: key, child: const PlayerBar()),
          ),
          size: const Size(1280, 700),
          overrides: [
            cover(
              withColours
                  ? const PlayingCoverColorsFound(colors)
                  : const PlayingCoverColorsNone(),
            ),
          ],
        );
        await tester.pump(const Duration(milliseconds: 500));
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final bytes = await tester.runAsync(() async {
          final image = await boundary.toImage();
          return (await image.toByteData())!;
        });
        // Pixel (640, 0) is the top row of the bar's own paint area.
        final offset = (0 * boundary.size.width.toInt() + 640) * 4;
        final top = Color.fromARGB(
          bytes!.getUint8(offset + 3),
          bytes.getUint8(offset),
          bytes.getUint8(offset + 1),
          bytes.getUint8(offset + 2),
        );
        expect(top.toARGB32(), schemeOf(tester).outlineVariant.toARGB32());
      });
    }

    testWidgets('colours tint the bar by the strength constant', (
      tester,
    ) async {
      await pumpWithPlayer(
        tester,
        _bar,
        size: const Size(1280, 700),
        overrides: [cover(const PlayingCoverColorsFound(colors))],
      );
      final painted = await stopsOf(tester);
      final want = expected(schemeOf(tester), playerBarTintStrength);
      expect(painted, hasLength(want.length));
      for (var i = 0; i < want.length; i++) {
        expect(painted[i].a, closeTo(want[i].a, 0.005));
        expect(painted[i].toARGB32() & 0xFFFFFF, want[i].toARGB32() & 0xFFFFFF);
      }
      expect(painted.any((c) => c.a > 0), isTrue);
    });

    testWidgets('no colours: the flat surfaceContainerLow, no tint', (
      tester,
    ) async {
      await pumpWithPlayer(
        tester,
        _bar,
        size: const Size(1280, 700),
        overrides: [cover(const PlayingCoverColorsNone())],
      );
      final painted = await stopsOf(tester);
      expect(painted.every((c) => c.a == 0), isTrue);
      final base = tester
          .widgetList<ColoredBox>(
            find.descendant(
              of: find.byType(CoverTintBackground),
              matching: find.byType(ColoredBox),
            ),
          )
          .first;
      expect(base.color, schemeOf(tester).surfaceContainerLow);
    });

    for (final kind in [AppColorKind.wallpaper, AppColorKind.custom]) {
      testWidgets('the tint takes the app colours on ${kind.name}', (
        tester,
      ) async {
        await pumpWithPlayer(
          tester,
          _bar,
          size: const Size(1280, 700),
          overrides: appColorWithoutCover(kind),
        );
        expectAppColorTint(tester, find.byType(CoverTintBackground));
      });
    }

    testWidgets('pending colours pass the loading flag', (tester) async {
      await pumpWithPlayer(
        tester,
        _bar,
        size: const Size(1280, 700),
        overrides: [cover(const PlayingCoverColorsPending())],
      );
      final tint = tester.widget<CoverTintBackground>(
        find.byType(CoverTintBackground),
      );
      expect(tint.loading, isTrue);
      expect(tint.palette, isNull);
      expect(tint.strength, playerBarTintStrength);
    });

    test('the tint strength is a fraction the contrast test can divide by', () {
      expect(playerBarTintStrength, greaterThan(0));
      expect(playerBarTintStrength, lessThanOrEqualTo(1));
    });

    // The painted stops are scaled by the strength constant; undoing that
    // gives the full-strength tint, the worst case for any value up to 1.
    for (final brightness in Brightness.values) {
      for (final p in const {
        'saturated': [0xFFE63946, 0xFFFF7F11, 0xFFD90368],
        'dark': [0xFF0D1B2A, 0xFF1B263B, 0xFF415A77],
      }.entries) {
        testWidgets('title and artist keep 4.5:1 at full tint '
            '(${p.key}, ${brightness.name})', (tester) async {
          await pumpWithPlayer(
            tester,
            _bar,
            size: const Size(1280, 700),
            brightness: brightness,
            overrides: [
              cover(
                PlayingCoverColorsFound(
                  CoverColors(seed: p.value.first, palette: p.value),
                ),
              ),
            ],
          );
          final painted = await stopsOf(tester);
          final s = schemeOf(tester);
          expect(painted.any((c) => c.a > 0), isTrue);
          for (final c in painted) {
            final full = c.withValues(
              alpha: (c.a / playerBarTintStrength).clamp(0.0, 1.0),
            );
            final blend = Color.alphaBlend(full, s.surfaceContainerLow);
            for (final text in [s.onSurface, s.onSurfaceVariant]) {
              expect(_contrast(text, blend), greaterThanOrEqualTo(4.5));
            }
          }
        });
      }
    }
  });
  testWidgets('the artists are joined, then a failure takes their place', (
    tester,
  ) async {
    await pumpWithPlayer(
      tester,
      _bar,
      size: const Size(1280, 700),
      overrides: [
        trackInfoProvider.overrideWith(
          (ref, id) => Stream.value(
            TrackInfo(
              id: id,
              title: 'Shape of You',
              artist: 'Eminem;Rihanna',
              artists: const ['Eminem', 'Rihanna'],
              status: TrackAvailability.present,
              relPath: 'a.flac',
            ),
          ),
        ),
      ],
    );
    await settleIo(tester);
    expect(find.text('Eminem, Rihanna'), findsOneWidget);

    await pumpWithPlayer(
      tester,
      _bar,
      size: const Size(900, 700),
      textScale: 2,
      overrides: [
        trackInfoProvider.overrideWith(
          (ref, id) => Stream.value(
            TrackInfo(
              id: id,
              title: 'Shape of You',
              artist: 'Eminem;Rihanna',
              artists: const ['Eminem', 'Rihanna'],
              status: TrackAvailability.present,
              relPath: 'a.flac',
            ),
          ),
        ),
        currentFailureProvider.overrideWithValue(
          const PlayFailure(PlayFailureKind.fileMissing),
        ),
      ],
    );
    await settleIo(tester);
    final line = tester.widget<Text>(find.text('File not found'));
    final scheme = Theme.of(tester.element(find.byType(PlayerBar))).colorScheme;
    expect(line.style!.color, scheme.error);
    expect(find.text('Eminem, Rihanna'), findsNothing);
  });
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
