import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/online/ui/source/refresh_keys.dart';
import 'package:kanaru/src/playback/domain/play_intent.dart';
import 'package:kanaru/src/playback/domain/repeat_mode.dart';
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:kanaru/src/playback/state/playback_position_provider.dart';
import 'package:kanaru/src/playback/ui/sound/sound_button.dart';
import 'package:kanaru/src/platform/state/system_audio_provider.dart';
import 'package:kanaru/src/playback/state/playback_settings_providers.dart';
import 'package:kanaru/src/shell/state/right_panel.dart';
import 'package:kanaru/src/shell/ui/desktop_playback_keys.dart';
import 'package:kanaru/src/shell/ui/player_bar.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../screens/now_playing/support/song_menu_pump.dart';
import '../support/async_settle.dart';
import '../support/fake_system_audio.dart';
import '../playback/ui/sound/sound_test_host.dart' show watchDesktopSilence;
import '../support/icon_button_finders.dart';
import 'support/desktop_now_playing_host.dart';

Future<void> _key(
  WidgetTester tester,
  DesktopHost host,
  LogicalKeyboardKey key, {
  bool repeat = false,
  LogicalKeyboardKey? modifier,
}) async {
  await tester.runAsync(() async {
    if (modifier != null) await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyDownEvent(key);
    if (repeat) {
      // reuse-ok: test-real-sleep: clock-under-test: the key repeat must come after desktopSeekRepeatInterval of real time
      await Future<void>.delayed(desktopSeekRepeatInterval);
      await tester.sendKeyRepeatEvent(key);
    }
    await tester.sendKeyUpEvent(key);
    if (modifier != null) await tester.sendKeyUpEvent(modifier);
    await host.h.settle();
  });
  await tester.pump();
}

Future<void> _focusShell(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
  expect(FocusManager.instance.primaryFocus, isNotNull);
  expect(
    FocusManager.instance.primaryFocus,
    isNot(FocusManager.instance.rootScope),
  );
}

Duration _position(DesktopHost host) =>
    host.container.read(playbackPositionProvider).value?.position ??
    Duration.zero;

Future<void> _expectSoundKeysIgnored(
  WidgetTester tester,
  DesktopHost host,
) async {
  final initial = host.container.read(volumeSettingProvider);
  final speed = host.container.read(speedProvider);
  for (final key in [
    LogicalKeyboardKey.keyM,
    LogicalKeyboardKey.bracketLeft,
    LogicalKeyboardKey.bracketRight,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowUp,
  ]) {
    await _key(tester, host, key);
    expect(
      host.container.read(volumeSettingProvider),
      initial,
      reason: key.debugName,
    );
    expect(host.container.read(speedProvider), speed, reason: key.debugName);
  }
}

void main() {
  testWidgets(
    'outside Now Playing with no focus, Down and Up leave sound alone',
    (tester) async {
      final host = await pumpDesktopShell(tester);
      await host.run(tester, () => host.h.c.setVolume(55));
      for (final key in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowUp,
      ]) {
        await _key(tester, host, key);
        expect(host.container.read(volumeSettingProvider), 55);
      }
    },
  );

  testWidgets('M and brackets work with an empty queue, only brackets repeat', (
    tester,
  ) async {
    final host = await pumpDesktopShell(tester, play: false);
    expect(host.h.c.queueState.items, isEmpty);
    await host.run(tester, () => host.h.c.setVolume(55));
    await _key(tester, host, LogicalKeyboardKey.keyM, repeat: true);
    expect(host.container.read(volumeSettingProvider), 0);
    await _key(tester, host, LogicalKeyboardKey.keyM);
    expect(host.container.read(volumeSettingProvider), 55);
    await _key(tester, host, LogicalKeyboardKey.bracketLeft, repeat: true);
    expect(host.container.read(speedProvider), 0.90);
    await _key(tester, host, LogicalKeyboardKey.bracketRight, repeat: true);
    expect(host.container.read(speedProvider), 1);
  });

  testWidgets('M mutes and pauses a playing song once per press', (
    tester,
  ) async {
    final host = await pumpDesktopShell(tester);
    await watchDesktopSilence(tester, host);
    await host.run(tester, host.h.c.playPause);
    expect(host.h.c.intent, PlayIntent.playing);
    await _key(tester, host, LogicalKeyboardKey.keyM, repeat: true);
    expect(host.container.read(volumeSettingProvider), 0);
    expect(host.h.c.intent, PlayIntent.paused);
    await _key(tester, host, LogicalKeyboardKey.keyM);
    expect(host.h.c.intent, PlayIntent.playing);
  });

  testWidgets('sound shortcuts leave modified keys alone', (tester) async {
    final host = await pumpDesktopShell(tester);
    host.container.read(nowPlayingPanelProvider.notifier).open();
    await settleSlide(tester);
    await host.run(tester, () => host.h.c.setVolume(55));
    for (final modifier in [
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.metaLeft,
    ]) {
      for (final key in [
        LogicalKeyboardKey.keyM,
        LogicalKeyboardKey.bracketLeft,
        LogicalKeyboardKey.bracketRight,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowUp,
      ]) {
        await _key(tester, host, key, modifier: modifier);
        expect(host.container.read(volumeSettingProvider), 55);
        expect(host.container.read(speedProvider), 1);
      }
    }
  });

  for (final button in [false, true]) {
    testWidgets(
      'Up and Down repeat by five and reveal for one second with ${button ? 'header button' : 'Now Playing'} focused',
      (tester) async {
        final host = await pumpDesktopShell(tester);
        await host.run(tester, () => host.h.c.setVolume(55));
        host.container.read(nowPlayingPanelProvider.notifier).open();
        await settleSlide(tester);
        final sound = find.byType(SoundButton);
        final slider = find.descendant(
          of: sound,
          matching: find.byType(KSlider),
        );
        if (button) {
          tester.widget<SoundButton>(sound).focusNode.requestFocus();
          await tester.pump();
          expect(
            tester.widget<SoundButton>(sound).focusNode.hasPrimaryFocus,
            isTrue,
          );
        }
        expect(slider, findsNothing);
        await host.run(tester, () async {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
        });
        expect(host.container.read(volumeSettingProvider), 45);
        await tester.pump(const Duration(milliseconds: 850));
        expect(slider, findsOneWidget);
        await host.run(tester, () async {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowUp);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
        });
        expect(host.container.read(volumeSettingProvider), 55);
        await tester.pump(const Duration(milliseconds: 900));
        expect(slider, findsOneWidget);
        await tester.pump(const Duration(milliseconds: 110));
        await tester.pump(KMotion.fast);
        expect(slider, findsNothing);
      },
    );
  }

  testWidgets('a tablet keyboard changes the system level and mute', (
    tester,
  ) async {
    final audio = FakeSystemAudio(index: 8, max: 15);
    final host = await pumpDesktopShell(
      tester,
      overrides: [systemAudioProvider.overrideWithValue(audio)],
    );
    host.container.read(nowPlayingPanelProvider.notifier).open();
    await settleSlide(tester);
    await _key(tester, host, LogicalKeyboardKey.arrowDown);
    await _key(tester, host, LogicalKeyboardKey.keyM);
    expect(audio.calls, ['set:7', 'mute']);
  });

  testWidgets(
    'in Now Playing, a dialog or the song menu keeps the sound keys',
    (tester) async {
      final host = await pumpDesktopShell(tester);
      await host.run(tester, () => host.h.c.setVolume(55));
      host.container.read(nowPlayingPanelProvider.notifier).open();
      await settleSlide(tester);
      final page = find.byType(DesktopNowPlaying);
      await tester.tap(
        find.descendant(of: page, matching: find.byIcon(KIcons.moreVert)),
      );
      await menuLoads(tester);
      await _expectSoundKeysIgnored(tester, host);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      showKDialog<void>(
        tester.element(page),
        builder: (_) => const AlertDialog(content: Text('dialog')),
      );
      await tester.pumpAndSettle();
      await _expectSoundKeysIgnored(tester, host);
    },
  );

  for (final focused in [false, true]) {
    final mode = focused ? 'with focus in the shell' : 'with nothing focused';
    group('desktop playback keys $mode', () {
      testWidgets(
        'Space toggles play and pause once per press, even on repeat',
        (tester) async {
          final host = await pumpDesktopShell(tester);
          if (focused) await _focusShell(tester);
          expect(host.h.c.intent, PlayIntent.paused);

          await _key(tester, host, LogicalKeyboardKey.space, repeat: true);
          expect(host.h.c.intent, PlayIntent.playing);

          await _key(tester, host, LogicalKeyboardKey.space, repeat: true);
          expect(host.h.c.intent, PlayIntent.paused);
        },
      );

      testWidgets('Left and Right seek by 5 s and repeat while held', (
        tester,
      ) async {
        final host = await pumpDesktopShell(tester);
        host.h.engine.emit(
          EngineLoaded(host.h.loadedToken, const Duration(minutes: 3)),
        );
        await settleIo(tester);
        if (focused) await _focusShell(tester);

        await _key(tester, host, LogicalKeyboardKey.arrowRight);
        expect(_position(host), const Duration(seconds: 5));

        await _key(tester, host, LogicalKeyboardKey.arrowRight, repeat: true);
        expect(_position(host), const Duration(seconds: 15));

        await _key(tester, host, LogicalKeyboardKey.arrowLeft);
        expect(_position(host), const Duration(seconds: 10));

        await _key(tester, host, LogicalKeyboardKey.arrowLeft, repeat: true);
        expect(_position(host), Duration.zero);
      });

      testWidgets(
        'rapid arrow repeat events within throttle interval are dropped',
        (tester) async {
          final host = await pumpDesktopShell(tester);
          host.h.engine.emit(
            EngineLoaded(host.h.loadedToken, const Duration(minutes: 3)),
          );
          await settleIo(tester);
          if (focused) await _focusShell(tester);

          // First key down seeks by 5s.
          await tester.runAsync(() async {
            await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
            // Rapid repeats without delay (< 80ms) are dropped.
            await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
            await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
            await host.h.settle();
          });
          await tester.pump();

          // Only the key down seek took effect.
          expect(_position(host), const Duration(seconds: 5));
        },
      );

      testWidgets('Ctrl+S toggles shuffle once per press', (tester) async {
        final host = await pumpDesktopShell(tester);
        if (focused) await _focusShell(tester);
        expect(host.container.read(shuffleSettingProvider), isFalse);

        await _key(
          tester,
          host,
          LogicalKeyboardKey.keyS,
          modifier: LogicalKeyboardKey.controlLeft,
          repeat: true,
        );
        expect(host.container.read(shuffleSettingProvider), isTrue);

        await _key(
          tester,
          host,
          LogicalKeyboardKey.keyS,
          modifier: LogicalKeyboardKey.controlLeft,
          repeat: true,
        );
        expect(host.container.read(shuffleSettingProvider), isFalse);
      });

      testWidgets('Ctrl+R steps the repeat mode once per press', (
        tester,
      ) async {
        final host = await pumpDesktopShell(tester);
        if (focused) await _focusShell(tester);
        RepeatMode mode() => host.container.read(repeatSettingProvider);
        expect(mode(), RepeatMode.off);

        for (final next in [RepeatMode.all, RepeatMode.one, RepeatMode.off]) {
          await _key(
            tester,
            host,
            LogicalKeyboardKey.keyR,
            modifier: LogicalKeyboardKey.controlLeft,
            repeat: true,
          );
          expect(mode(), next);
        }
      });
    });
  }

  testWidgets('Ctrl+R with an empty queue does nothing', (tester) async {
    final host = await pumpDesktopShell(tester, play: false);
    await _key(
      tester,
      host,
      LogicalKeyboardKey.keyR,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    expect(host.container.read(repeatSettingProvider), RepeatMode.off);
  });

  group('Ctrl+R on a page that refreshes with F5', () {
    for (final inside in [true, false]) {
      testWidgets('steps the repeat mode once and does not refresh, focus '
          '${inside ? 'inside' : 'outside'} the page', (tester) async {
        var refreshes = 0;
        final pageFocus = FocusNode();
        addTearDown(pageFocus.dispose);
        final host = await pumpDesktopShell(
          tester,
          routes: [
            GoRoute(
              path: '/online',
              builder: (_, _) => RefreshKeys(
                onRefresh: () => refreshes++,
                child: Center(
                  child: TextButton(
                    focusNode: pageFocus,
                    onPressed: () {},
                    child: const Text('page button'),
                  ),
                ),
              ),
            ),
          ],
        );
        host.routerRef.go('/online');
        await tester.pumpAndSettle();
        if (inside) {
          pageFocus.requestFocus();
          await tester.pump();
          expect(pageFocus.hasPrimaryFocus, isTrue);
        } else {
          pageFocus.unfocus();
          await tester.pump();
          expect(pageFocus.hasFocus, isFalse);
        }

        await _key(
          tester,
          host,
          LogicalKeyboardKey.keyR,
          modifier: LogicalKeyboardKey.controlLeft,
        );
        expect(host.container.read(repeatSettingProvider), RepeatMode.all);
        expect(refreshes, 0);

        await _key(tester, host, LogicalKeyboardKey.f5);
        expect(refreshes, 1);
        expect(host.container.read(repeatSettingProvider), RepeatMode.all);
      });
    }
  });

  testWidgets(
    'Space while a button has focus plays/pauses without pressing the button; '
    'Enter still presses the button',
    (tester) async {
      var presses = 0;
      final buttonFocus = FocusNode();
      addTearDown(buttonFocus.dispose);
      final host = await pumpDesktopShell(
        tester,
        routes: [
          GoRoute(
            path: '/button',
            builder: (_, _) => Center(
              child: TextButton(
                focusNode: buttonFocus,
                onPressed: () => presses++,
                child: const Text('action'),
              ),
            ),
          ),
        ],
      );
      host.routerRef.go('/button');
      await tester.pumpAndSettle();
      buttonFocus.requestFocus();
      await tester.pump();
      expect(buttonFocus.hasPrimaryFocus, isTrue);

      await _key(tester, host, LogicalKeyboardKey.space, repeat: true);
      expect(host.h.c.intent, PlayIntent.playing);
      expect(presses, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(presses, 1);
    },
  );

  testWidgets('with an empty queue, Space activates a focused button', (
    tester,
  ) async {
    var presses = 0;
    final buttonFocus = FocusNode();
    addTearDown(buttonFocus.dispose);
    final host = await pumpDesktopShell(
      tester,
      play: false,
      routes: [
        GoRoute(
          path: '/button',
          builder: (_, _) => Center(
            child: TextButton(
              focusNode: buttonFocus,
              onPressed: () => presses++,
              child: const Text('action'),
            ),
          ),
        ),
      ],
    );
    host.routerRef.go('/button');
    await tester.pumpAndSettle();
    buttonFocus.requestFocus();
    await tester.pump();

    await _key(tester, host, LogicalKeyboardKey.space);
    expect(presses, 1);
  });

  testWidgets(
    'Space on a focused icon button presses it and does not play or pause; '
    'Space on a row-like focus still plays',
    (tester) async {
      var presses = 0;
      final buttonFocus = FocusNode();
      final rowFocus = FocusNode();
      addTearDown(buttonFocus.dispose);
      addTearDown(rowFocus.dispose);
      final host = await pumpDesktopShell(
        tester,
        routes: [
          GoRoute(
            path: '/button',
            builder: (_, _) => Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  KIconButton(
                    focusNode: buttonFocus,
                    icon: KIcons.heart,
                    tooltip: 'Heart',
                    onPressed: () => presses++,
                  ),
                  Focus(focusNode: rowFocus, child: const Text('row')),
                ],
              ),
            ),
          ),
        ],
      );
      host.routerRef.go('/button');
      await tester.pumpAndSettle();
      buttonFocus.requestFocus();
      await tester.pump();
      expect(KIconButton.ownsPrimaryFocus(), isTrue);
      expect(host.h.c.intent, PlayIntent.paused);

      await _key(tester, host, LogicalKeyboardKey.space);
      expect(presses, 1);
      expect(host.h.c.intent, PlayIntent.paused);

      // Enter presses it as before.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 300));
      expect(presses, 2);

      // Focus on something that is not an icon button: Space plays.
      rowFocus.requestFocus();
      await tester.pump();
      expect(KIconButton.ownsPrimaryFocus(), isFalse);
      await _key(tester, host, LogicalKeyboardKey.space);
      expect(presses, 2);
      expect(host.h.c.intent, PlayIntent.playing);
    },
  );

  testWidgets(
    'Space presses the player bar Queue toggle both ways and keeps its focus',
    (tester) async {
      final host = await pumpDesktopShell(tester);
      final glyph = find.descendant(
        of: find.byType(PlayerBar),
        matching: find.byIcon(KIcons.queueMusic),
      );
      Focus.of(tester.element(glyph)).requestFocus();
      await tester.pump();
      final node = FocusManager.instance.primaryFocus;
      expect(KIconButton.ownsPrimaryFocus(), isTrue);
      RightPanelKind kind() => host.container.read(rightPanelProvider);

      // Closed: the light button. Open: the Material tonal one. Space presses
      // both and never plays or pauses.
      for (final expected in [
        RightPanelKind.queue,
        RightPanelKind.closed,
        RightPanelKind.queue,
      ]) {
        await _key(tester, host, LogicalKeyboardKey.space);
        await tester.pump(const Duration(milliseconds: 400));
        expect(kind(), expected);
        expect(host.h.c.intent, PlayIntent.paused);
        expect(FocusManager.instance.primaryFocus, same(node));
        expect(KIconButton.ownsPrimaryFocus(), isTrue);
      }
    },
  );

  testWidgets(
    'Enter on the Queue toggle keeps the focus across open and close',
    (tester) async {
      final host = await pumpDesktopShell(tester);
      final glyph = find.descendant(
        of: find.byType(PlayerBar),
        matching: find.byIcon(KIcons.queueMusic),
      );
      Focus.of(tester.element(glyph)).requestFocus();
      await tester.pump();
      final node = FocusManager.instance.primaryFocus;
      for (final expected in [RightPanelKind.queue, RightPanelKind.closed]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 400));
        expect(host.container.read(rightPanelProvider), expected);
        expect(FocusManager.instance.primaryFocus, same(node));
      }
    },
  );

  testWidgets(
    'Space and Enter on a focused more button report a keyboard press and '
    'do not play or pause',
    (tester) async {
      final calls = <bool>[];
      final host = await pumpDesktopShell(
        tester,
        routes: [
          GoRoute(
            path: '/more',
            builder: (_, _) => Center(
              child: KMoreButton(
                tooltip: 'More',
                onPressed: ({required viaKeyboard}) => calls.add(viaKeyboard),
              ),
            ),
          ),
        ],
      );
      host.routerRef.go('/more');
      await tester.pumpAndSettle();
      Focus.of(tester.element(find.byIcon(KIcons.moreVert))).requestFocus();
      await tester.pump();

      await _key(tester, host, LogicalKeyboardKey.space);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls, [true, true]);
      expect(host.h.c.intent, PlayIntent.paused);

      // A pointer press resets the answer.
      await tester.tap(find.byIcon(KIcons.moreVert));
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls, [true, true, false]);
    },
  );

  testWidgets('focused EditableText keeps Space, arrows, Ctrl+S and Ctrl+R', (
    tester,
  ) async {
    final host = await pumpDesktopShell(
      tester,
      routes: [
        GoRoute(
          path: '/field',
          builder: (_, _) => const Scaffold(body: TextField(autofocus: true)),
        ),
      ],
    );
    host.h.engine.emit(
      EngineLoaded(host.h.loadedToken, const Duration(minutes: 3)),
    );
    await settleIo(tester);
    host.routerRef.go('/field');
    await tester.pumpAndSettle();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<EditableText>(),
      isNotNull,
    );

    await _expectSoundKeysIgnored(tester, host);
    final commandsBefore = host.h.engine.commands.length;
    await _key(tester, host, LogicalKeyboardKey.space);
    await _key(tester, host, LogicalKeyboardKey.arrowRight, repeat: true);
    await _key(tester, host, LogicalKeyboardKey.arrowLeft);
    await _key(
      tester,
      host,
      LogicalKeyboardKey.keyS,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    expect(host.h.c.intent, PlayIntent.paused);
    expect(_position(host), Duration.zero);
    await _key(
      tester,
      host,
      LogicalKeyboardKey.keyR,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    expect(host.container.read(shuffleSettingProvider), isFalse);
    expect(host.container.read(repeatSettingProvider), RepeatMode.off);
    expect(host.h.engine.commands.length, commandsBefore);
  });

  group('ignored while a modal, sheet or menu is open', () {
    Future<void> expectIgnored(WidgetTester tester, DesktopHost host) async {
      final commandsBefore = host.h.engine.commands.length;
      await _key(tester, host, LogicalKeyboardKey.space);
      await _key(tester, host, LogicalKeyboardKey.arrowRight, repeat: true);
      await _key(
        tester,
        host,
        LogicalKeyboardKey.keyS,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      await _key(
        tester,
        host,
        LogicalKeyboardKey.keyR,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      expect(host.h.c.intent, PlayIntent.paused);
      expect(_position(host), Duration.zero);
      expect(host.container.read(shuffleSettingProvider), isFalse);
      expect(host.container.read(repeatSettingProvider), RepeatMode.off);
      expect(host.h.engine.commands.length, commandsBefore);
      // Arrow navigation can focus a menu item that Space would activate.
      await _expectSoundKeysIgnored(tester, host);
    }

    testWidgets('dialog open', (tester) async {
      final host = await pumpDesktopShell(tester);
      showKDialog<void>(
        tester.element(find.byType(Scaffold).first),
        builder: (_) => const AlertDialog(content: Text('dialog')),
      );
      await tester.pumpAndSettle();
      await expectIgnored(tester, host);
    });

    testWidgets('sheet open', (tester) async {
      final host = await pumpDesktopShell(tester);
      showKSheet<void>(
        tester.element(find.byType(Scaffold).first),
        builder: (_) => const SizedBox(height: 200, child: Text('sheet')),
      );
      await tester.pumpAndSettle();
      await expectIgnored(tester, host);
    });

    testWidgets('MenuAnchor menu open', (tester) async {
      final host = await pumpDesktopShell(tester);
      await tester.tap(
        byIconButton('Stop at the end'),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Repeat this song'), findsOneWidget);
      await expectIgnored(tester, host);
    });

    testWidgets('PopupMenuButton menu open', (tester) async {
      final host = await pumpDesktopShell(
        tester,
        routes: [
          GoRoute(
            path: '/popup',
            builder: (_, _) => Center(
              child: PopupMenuButton<int>(
                child: const Text('open popup'),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 1, child: Text('popup item')),
                ],
              ),
            ),
          ),
        ],
      );
      host.routerRef.go('/popup');
      await tester.pumpAndSettle();
      await tester.tap(find.text('open popup'));
      await tester.pumpAndSettle();
      expect(find.text('popup item'), findsOneWidget);
      await expectIgnored(tester, host);
    });
  });

  testWidgets(
    'when the volume Slider has focus, Left and Right adjust the slider '
    'without seeking, while Space and Ctrl+S still control playback',
    (tester) async {
      final host = await pumpDesktopShell(tester);
      host.h.engine.emit(
        EngineLoaded(host.h.loadedToken, const Duration(minutes: 3)),
      );
      await host.run(tester, () => host.h.c.setVolume(50));
      await settleIo(tester);

      final sliderFocusNode = tester
          .widget<Focus>(
            find
                .descendant(
                  of: find.byType(Slider),
                  matching: find.byType(Focus),
                )
                .last,
          )
          .focusNode!;
      sliderFocusNode.requestFocus();
      await tester.pump();
      expect(sliderFocusNode.hasPrimaryFocus, isTrue);

      final initialVolume = host.container.read(volumeSettingProvider);
      expect(initialVolume, 50);
      await _key(tester, host, LogicalKeyboardKey.arrowDown);
      expect(host.container.read(volumeSettingProvider), 45);
      await _key(tester, host, LogicalKeyboardKey.arrowUp);
      expect(host.container.read(volumeSettingProvider), 50);

      await _key(tester, host, LogicalKeyboardKey.arrowRight);
      expect(host.container.read(volumeSettingProvider), greaterThan(50));
      expect(
        _position(host),
        Duration.zero,
        reason: 'slider consumed ArrowRight so the track did not seek',
      );

      final afterRight = host.container.read(volumeSettingProvider);
      await _key(tester, host, LogicalKeyboardKey.arrowLeft);
      expect(host.container.read(volumeSettingProvider), lessThan(afterRight));
      expect(_position(host), Duration.zero);

      await _key(tester, host, LogicalKeyboardKey.space);
      expect(host.h.c.intent, PlayIntent.playing);
      await _key(
        tester,
        host,
        LogicalKeyboardKey.keyS,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      expect(host.container.read(shuffleSettingProvider), isTrue);
    },
  );
}
