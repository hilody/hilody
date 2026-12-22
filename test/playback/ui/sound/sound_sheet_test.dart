import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/platform/state/system_audio_provider.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/ui/sound/sound_replay_gain_row.dart';
import 'package:hilody/src/playback/ui/sound/sound_sheet.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ui_host.dart';
import 'sound_test_host.dart';

/// The speeds the engine got since [base] (the load already sent one).
List<double> _sent(UiHost host, int base) => host.h.engine.speeds.sublist(base);

Widget _opener() => Builder(
  builder: (context) => TextButton(
    onPressed: () => showSoundSheet(context),
    child: const Text('open'),
  ),
);

Future<UiHost> _pumpSheet(
  WidgetTester tester, {
  List<Override> overrides = const [],
  Size size = const Size(412, 900),
  double textScale = 1,
  RecordingSystemAudio? audio,
  List<RouteBase> routes = const [],
}) async {
  final host = await pumpWithPlayer(
    tester,
    _opener(),
    size: size,
    textScale: textScale,
    overrides: [
      if (audio != null) systemAudioProvider.overrideWithValue(audio),
      ...overrides,
    ],
    routes: routes,
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await host.run(tester, () async {});
  await tester.pumpAndSettle();
  return host;
}

void main() {
  for (final size in const [Size(390, 844), Size(1300, 800)]) {
    testWidgets('modal title style at $size', (tester) async {
      await _pumpSheet(tester, size: size);
      final title = find.text('Sound');
      final style = tester.widget<Text>(title).style!;
      expect(
        style.fontSize,
        Theme.of(tester.element(title)).textTheme.titleMedium!.fontSize,
      );
      expect(style.fontWeight, FontWeight.w700);
    });
  }

  testWidgets('song speed follows the chips and toggles in place', (
    tester,
  ) async {
    final host = await _pumpSheet(tester);
    await checkSongSpeedRow(tester, host, height: 48);
  });

  testWidgets('a bottom sheet at any width, with the title and no extras', (
    tester,
  ) async {
    await _pumpSheet(tester, size: const Size(800, 900));
    final sheet = tester.getRect(find.byType(SoundSheet));
    // Still a bottom sheet on a wide mobile window, capped and centred.
    expect(sheet.width, KLayout.sheet, reason: 'not a dialog');
    expect(sheet.center.dx, 400);
    expect(sheet.bottom, greaterThan(850));
    expect(find.text('Sound'), findsOneWidget);
    expect(find.byIcon(KIcons.close), findsNothing);
    expect(find.byIcon(KIcons.help), findsNothing, reason: 'no hint icon');
    expect(find.byIcon(KIcons.info), findsNothing);
  });

  testWidgets('sections in order: volume, speed, output, line, ReplayGain', (
    tester,
  ) async {
    await _pumpSheet(tester, audio: RecordingSystemAudio());
    double top(String text) => tester.getTopLeft(find.text(text).first).dy;
    final order = [
      top('Sound'),
      top('Volume'),
      top('Speed'),
      top('Output'),
      top('ReplayGain · Off'),
    ];
    expect(order, orderedEquals([...order]..sort()));
    expect(find.text('Phone speaker'), findsOneWidget);
  });

  testWidgets('without a system output (Linux, iPhone) there is no Output', (
    tester,
  ) async {
    await _pumpSheet(tester);
    expect(find.text('Output'), findsNothing);
    expect(find.text('ReplayGain · Off'), findsOneWidget);
  });

  testWidgets('vertical and diagonal drags on both sliders keep it open', (
    tester,
  ) async {
    final host = await _pumpSheet(tester);
    for (var i = 0; i < 2; i++) {
      for (final offset in const [Offset(0, 300), Offset(40, 300)]) {
        // Commands start in real time, as in the app.
        await host.run(tester, () async {
          final g = await tester.startGesture(
            tester.getCenter(find.byType(KSlider).at(i)),
          );
          await g.moveBy(offset);
          await g.up();
        });
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(SoundSheet), findsOneWidget, reason: '$i $offset');
      }
    }
  });

  testWidgets('a drag that starts on the title closes it', (tester) async {
    await _pumpSheet(tester);
    await tester.fling(find.text('Sound'), const Offset(0, 500), 1500);
    await tester.pumpAndSettle();
    expect(find.byType(SoundSheet), findsNothing);
  });

  testWidgets('speed: nothing is sent while dragging, one command on release', (
    tester,
  ) async {
    final host = await _pumpSheet(tester);
    final base = host.h.engine.speeds.length;
    final box = tester.getRect(find.byType(KSlider).at(1));
    final g = await tester.startGesture(
      Offset(box.left + box.width / 3, box.center.dy),
    );
    await g.moveTo(Offset(box.left + box.width * 0.6, box.center.dy));
    await tester.pump();
    await g.moveTo(Offset(box.right - 1, box.center.dy));
    await tester.pump();
    expect(_sent(host, base), isEmpty);
    await host.run(tester, g.up);
    expect(_sent(host, base), [2.0]);
  });

  testWidgets('a chip applies at once; − held applies once on release', (
    tester,
  ) async {
    final host = await _pumpSheet(tester);
    final base = host.h.engine.speeds.length;
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(KChip, '1.50'));
      await host.h.settle();
    });
    await tester.pump();
    expect(_sent(host, base), [1.5]);
    final g = await tester.startGesture(
      tester.getCenter(find.byType(KHoldRepeat).first),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(_sent(host, base), [1.5], reason: 'held: not yet');
    await tester.runAsync(() async {
      await g.up();
      await host.h.settle();
    });
    await tester.pump();
    expect(_sent(host, base), hasLength(2));
    expect(host.h.engine.speeds.last, lessThan(1.5));
  });

  testWidgets('a busy command chain does not pull the thumb back', (
    tester,
  ) async {
    final host = await _pumpSheet(tester);
    // Made in real time, like the commands that wait on it.
    final gate = (await tester.runAsync(() async => Completer<void>()))!;
    host.h.engine.speedGate = gate.future;
    // The commands wait on the engine; the taps themselves must not.
    await tester.runAsync(() => tester.tap(find.widgetWithText(KChip, '1.50')));
    await tester.pump();
    await tester.runAsync(() => tester.tap(find.byType(KHoldRepeat).last));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sliderOf(tester, 1).value, closeTo(1.55, 1e-9));
    await host.run(tester, () async => gate.complete());
    expect(sliderOf(tester, 1).value, closeTo(1.55, 1e-9));
    expect(host.h.engine.speeds.last, closeTo(1.55, 1e-9));
  });

  testWidgets('Esc and Back end the typing; the next one closes the sheet', (
    tester,
  ) async {
    await _pumpSheet(tester);
    await tester.tap(find.text('1.00×').first);
    await tester.pump();
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(SoundSheet), findsOneWidget, reason: 'sheet stays');

    await tester.tap(find.text('1.00×').first);
    await tester.pump();
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(
      find.byType(SoundSheet),
      findsOneWidget,
      reason: 'Back: typing only',
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SoundSheet), findsNothing);
  });

  testWidgets('Esc with nothing typed closes the sheet', (tester) async {
    await _pumpSheet(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(SoundSheet), findsNothing);
  });

  testWidgets(
    'with the keyboard up the field stays visible at 360 x 640, 200 %',
    (tester) async {
      await _pumpSheet(
        tester,
        size: const Size(360, 640),
        textScale: 2,
        audio: RecordingSystemAudio(),
      );
      await tester.tap(find.text('1.00×').first);
      await tester.pump();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final field = tester.getRect(find.byType(TextField));
      expect(field.bottom, lessThanOrEqualTo(640 - 300));
      expect(field.top, greaterThanOrEqualTo(0));
    },
  );

  testWidgets('large text on a small window scrolls instead of overflowing', (
    tester,
  ) async {
    await _pumpSheet(
      tester,
      size: const Size(360, 640),
      textScale: 2,
      audio: RecordingSystemAudio(),
    );
    expect(tester.takeException(), isNull);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).last);
    expect(scroll.position.maxScrollExtent, greaterThan(0));
  });

  testWidgets('ReplayGain closes the sheet and Now Playing, goes once', (
    tester,
  ) async {
    var arrivals = 0;
    final host = await _pumpSheet(
      tester,
      routes: [
        GoRoute(
          path: '/settings/playback',
          builder: (context, state) {
            arrivals++;
            expect(state.uri.queryParameters['section'], 'sound');
            return const Scaffold(body: Text('playback settings'));
          },
        ),
      ],
    );
    host.container.read(nowPlayingPanelProvider.notifier).open();
    final row = find.text('ReplayGain · Off');
    await tester.tap(row);
    await tester.tap(row, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(SoundSheet), findsNothing);
    expect(find.text('playback settings'), findsOneWidget);
    expect(host.container.read(nowPlayingPanelProvider).open, isFalse);
    expect(arrivals, 1);
  });

  testWidgets('two ReplayGain taps in one frame close and navigate once', (
    tester,
  ) async {
    final panel = _CountingPanel();
    await _pumpSheet(
      tester,
      overrides: [nowPlayingPanelProvider.overrideWith(() => panel)],
      routes: [
        GoRoute(
          path: '/settings/playback',
          builder: (context, state) =>
              const Scaffold(body: Text('playback settings')),
        ),
      ],
    );
    final tap = tester
        .widget<SoundReplayGainRow>(find.byType(SoundReplayGainRow))
        .onTap;
    tap();
    tap();
    await tester.pumpAndSettle();
    expect(panel.closes, 1);
    expect(find.text('playback settings'), findsOneWidget);
  });

  testWidgets('a ReplayGain tap that lands while Back closes the sheet goes '
      'nowhere', (tester) async {
    final panel = _CountingPanel();
    await _pumpSheet(
      tester,
      overrides: [nowPlayingPanelProvider.overrideWith(() => panel)],
      routes: [
        GoRoute(
          path: '/settings/playback',
          builder: (context, state) =>
              const Scaffold(body: Text('playback settings')),
        ),
      ],
    );
    final tap = tester
        .widget<SoundReplayGainRow>(find.byType(SoundReplayGainRow))
        .onTap;
    await tester.binding.handlePopRoute();
    await tester.pump();
    tap();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('open'), findsOneWidget);
    expect(find.text('playback settings'), findsNothing);
    expect(panel.closes, 0);
  });

  for (final (index, name) in [(0, 'volume'), (1, 'speed')]) {
    testWidgets('a fast downward fling on the $name slider does not close it', (
      tester,
    ) async {
      final host = await _pumpSheet(tester);
      await host.run(tester, () async {
        await tester.fling(
          find.byType(KSlider).at(index),
          const Offset(0, 500),
          2500,
        );
      });
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SoundSheet), findsOneWidget);
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('typing a speed does not change the height of the sheet or '
        'move the sections above, text ×$scale', (tester) async {
      await _pumpSheet(tester, textScale: scale);
      final sheet = tester.getSize(find.byType(SoundSheet));
      final volume = tester.getTopLeft(find.text('Volume'));
      final speed = tester.getTopLeft(find.text('Speed'));
      await tester.tap(find.text('1.00×').first);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.getSize(find.byType(SoundSheet)), sheet);
      expect(tester.getTopLeft(find.text('Volume')), volume);
      expect(tester.getTopLeft(find.text('Speed')), speed);
    });
  }

  group('the on-screen keyboard of the speed field', () {
    Future<UiHost> typeWithKeyboard(WidgetTester tester) async {
      final host = await _pumpSheet(tester);
      await tester.tap(find.text('1.00×').first);
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(TextField), '1.17');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      return host;
    }

    Future<void> hideKeyboard(WidgetTester tester) async {
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
    }

    testWidgets('hiding it ends the typing with the old speed, the sheet '
        'stays, the next Back closes it', (tester) async {
      final host = await typeWithKeyboard(tester);
      final base = host.h.engine.speeds.length;
      await hideKeyboard(tester);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('1.00×'), findsWidgets);
      expect(find.byType(SoundSheet), findsOneWidget);
      expect(_sent(host, base), isEmpty, reason: 'nothing was set');
      await tester.pump(const Duration(seconds: 1));
      expect(_sent(host, base), isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SoundSheet), findsNothing);
    });

    testWidgets('Done with the keyboard up sets once', (tester) async {
      final host = await typeWithKeyboard(tester);
      final base = host.h.engine.speeds.length;
      await host.run(tester, () async {
        await tester.testTextInput.receiveAction(TextInputAction.done);
      });
      await hideKeyboard(tester);
      expect(find.byType(TextField), findsNothing);
      expect(_sent(host, base), [closeTo(1.15, 1e-9)]);
      expect(find.byType(SoundSheet), findsOneWidget);
    });

    testWidgets('a tap outside with the keyboard up sets', (tester) async {
      final host = await typeWithKeyboard(tester);
      final base = host.h.engine.speeds.length;
      await host.run(tester, () async {
        await tester.tapAt(tester.getCenter(find.text('Volume')));
      });
      await hideKeyboard(tester);
      expect(_sent(host, base), [closeTo(1.15, 1e-9)]);
    });

    testWidgets('turning the phone while typing without a keyboard neither '
        'crashes nor sets', (tester) async {
      final host = await _pumpSheet(tester);
      final base = host.h.engine.speeds.length;
      await tester.tap(find.text('1.00×').first);
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(TextField), '1.17');
      tester.view.physicalSize = const Size(900, 412);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_sent(host, base), isEmpty);
    });
  });
}

class _CountingPanel extends NowPlayingPanel {
  int closes = 0;

  @override
  void close() {
    closes++;
    super.close();
  }
}
