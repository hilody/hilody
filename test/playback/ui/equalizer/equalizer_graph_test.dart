import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/state/equalizer_editor.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_curve.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'equalizer_test_host.dart';

EqualizerState _on(List<double> gains, {String? preset}) =>
    EqualizerState(enabled: true, gains: gains, preset: preset);

List<double> _at(int band, double db) => [
  for (var i = 0; i < 10; i++) i == band ? db : 0,
];

List<String> _haptics(WidgetTester tester) {
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        calls.add('${call.arguments}');
      }
      return null;
    },
  );
  return calls;
}

void main() {
  test('the curve passes through every dot', () {
    const size = Size(380, 224);
    const levels = <double>[12, -12, 12, -12, 6, 5, 4.5, -3, 0, 7];
    final points = equalizerCurve(levels, size);
    for (var i = 0; i < levels.length; i++) {
      final x = equalizerBandX(i, size.width);
      final at = points.firstWhere((p) => p.dx == x);
      expect(
        at.dy,
        closeTo(equalizerDbToY(levels[i], size.height), 1),
        reason: 'band $i',
      );
    }
  });

  testWidgets(
    'a drag is heard when the finger rests and saved once on release',
    (tester) async {
      final host = await openEqualizer(
        tester,
        state: _on(const [], preset: 'flat'),
      );
      final gesture = await dragUp(
        tester,
        dotOf(tester, 5),
        6 * phonePixelsPerDb,
      );
      await rest(tester);
      expect(host.heard.gains, _at(5, 6));
      expect(host.saved.gains, _at(5, 0));
      expect(host.writes, 0);
      await gesture.moveBy(const Offset(0, -phonePixelsPerDb));
      await tester.pump();
      await gesture.up();
      await settle(tester);
      expect(host.writes, 1);
      expect(host.saved.gains, _at(5, 7));
      expect(host.saved.preset, isNull);
      expect(host.heard.gains, _at(5, 7));
    },
  );

  // Every change the engine gets makes a small tick.
  testWidgets('a moving finger changes the sound once, on release', (
    tester,
  ) async {
    final host = await openEqualizer(tester);
    final before = host.engine.equalizers.length;
    final gesture = await dragUp(tester, dotOf(tester, 5), phonePixelsPerDb);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.moveBy(const Offset(0, -phonePixelsPerDb));
    }
    await tester.pump();
    expect(painterOf(tester).gains, _at(5, 7));
    expect(host.engine.equalizers, hasLength(before));
    await gesture.up();
    await settle(tester);
    expect(host.engine.equalizers, hasLength(before + 1));
    expect(host.heard.gains, _at(5, 7));
  });

  testWidgets('a drag dropped before the finger rests is never heard', (
    tester,
  ) async {
    final host = await openEqualizer(tester);
    final editor = host.ui.container.read(equalizerEditorProvider.notifier);
    for (final drop in [
      editor.cancel,
      () => editor.write(host.saved),
      () => editor.compare(true),
      // Runs what the closed page would: its onDispose.
      () => host.ui.container.invalidate(equalizerEditorProvider),
    ]) {
      editor.drag(_at(1, 3));
      drop();
      await settle(tester);
      expect(host.heard.gains, _at(1, 0));
    }
    expect(host.engine.equalizers.every((e) => e.gains[1] == 0), isTrue);
  });

  testWidgets('a press selects without moving, an off-step level stays', (
    tester,
  ) async {
    final host = await openEqualizer(tester, state: _on(_at(2, 2.3)));
    // Well above the dot: the level must not jump to the finger.
    await tester.tapAt(dotOf(tester, 2) - const Offset(0, 40));
    await settle(tester);
    expect(painterOf(tester).selected, 2);
    expect(host.writes, 0);
    expect(find.text('+2.3 dB'), findsOneWidget);
    // A tremble of a couple of pixels is no drag either.
    final gesture = await tester.startGesture(dotOf(tester, 2));
    await gesture.moveBy(const Offset(0, -15));
    await tester.pump();
    expect(painterOf(tester).gains[2], 2.3);
    await gesture.up();
    await settle(tester);
    expect(host.writes, 0);
  });

  testWidgets('a taken pointer gives back the saved level', (tester) async {
    final host = await openEqualizer(tester);
    final gesture = await dragUp(tester, dotOf(tester, 4), 30);
    await rest(tester);
    expect(host.heard.gains[4], greaterThan(0));
    await gesture.cancel();
    await settle(tester);
    expect(host.writes, 0);
    expect(host.heard.gains[4], 0);
    expect(painterOf(tester).gains[4], 0);
  });

  testWidgets('leaving the foreground drops the drag', (tester) async {
    final host = await openEqualizer(tester);
    final gesture = await dragUp(tester, dotOf(tester, 4), 30);
    await rest(tester);
    expect(host.heard.gains[4], greaterThan(0));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(host.heard.gains[4], 0);
    await gesture.cancel();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(host.writes, 0);
  });

  testWidgets('a finger gets a magnifier until it lifts; a mouse none', (
    tester,
  ) async {
    await openEqualizer(tester);
    final finger = await tester.startGesture(dotOf(tester, 7));
    await tester.pump();
    expect(painterOf(tester).zoom, 7);
    expect(painterOf(tester).zoomLabel, '4k · 0 dB');
    await finger.cancel();
    await tester.pump();
    expect(painterOf(tester).zoom, isNull);
    final mouse = await tester.startGesture(
      dotOf(tester, 7),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(painterOf(tester).zoom, isNull);
    await mouse.up();
    await settle(tester);
  });

  testWidgets('the phone ticks once as a level passes 0', (tester) async {
    await openEqualizer(tester, state: _on(_at(5, 2)));
    final calls = _haptics(tester);
    final gesture = await dragUp(tester, dotOf(tester, 5), 5);
    expect(calls, isEmpty);
    await gesture.moveBy(const Offset(0, 6 * phonePixelsPerDb));
    await tester.pump();
    expect(calls, ['HapticFeedbackType.selectionClick']);
    await gesture.up();
    await settle(tester);
  });

  testWidgets('desktop: no tick', (tester) async {
    await openEqualizer(tester, size: desktopSize, state: _on(_at(5, 2)));
    final calls = _haptics(tester);
    final gesture = await dragUp(
      tester,
      dotOf(tester, 5),
      -60,
      kind: PointerDeviceKind.mouse,
    );
    expect(painterOf(tester).gains[5], lessThan(0));
    expect(calls, isEmpty);
    await gesture.up();
    await settle(tester);
  });

  testWidgets('a double tap returns a band to 0', (tester) async {
    final host = await openEqualizer(tester, state: _on(_at(3, 4)));
    final at = dotOf(tester, 3);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await settle(tester);
    expect(host.saved.gains[3], 0);
  });

  testWidgets('wheel and keys step the band, arrows move along', (
    tester,
  ) async {
    final host = await openEqualizer(
      tester,
      size: desktopSize,
      state: _on(_at(1, 2.3)),
    );
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.tapAt(dotOf(tester, 8));
    await settle(tester);
    await tester.sendEventToBinding(pointer.hover(dotOf(tester, 8)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -50)));
    await settle(tester);
    expect(host.saved.gains[8], 0.5);

    await tester.tapAt(dotOf(tester, 1));
    await settle(tester);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await settle(tester);
    }

    await press(LogicalKeyboardKey.arrowUp);
    expect(host.saved.gains[1], 3);
    await press(LogicalKeyboardKey.pageDown);
    expect(host.saved.gains[1], 0);
    await press(LogicalKeyboardKey.pageUp);
    expect(host.saved.gains[1], 3);
    await press(LogicalKeyboardKey.digit0);
    expect(host.saved.gains[1], 0);
    await press(LogicalKeyboardKey.arrowRight);
    expect(painterOf(tester).selected, 2);
    await press(LogicalKeyboardKey.arrowDown);
    expect(host.saved.gains[2], -0.5);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(painterOf(tester).selected, 1);
  });

  testWidgets('a band is a slider for screen readers', (tester) async {
    final semantics = tester.ensureSemantics();
    final host = await openEqualizer(tester, state: _on(_at(5, 2.5)));
    expect(
      tester.getSemantics(find.bySemanticsLabel('1 kHz').first),
      isSemantics(
        isSlider: true,
        value: '+2.5 dB',
        increasedValue: '+3 dB',
        hasIncreaseAction: true,
      ),
    );
    tester.semantics.increase(find.semantics.byLabel('2 kHz'));
    await settle(tester);
    expect(host.saved.gains[6], 0.5);
    semantics.dispose();
  });

  testWidgets('the step buttons move the selected band', (tester) async {
    final host = await openEqualizer(tester);
    Finder button(String tooltip) =>
        find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == tooltip);
    await tapShown(tester, button('Raise by 0.5 dB'));
    expect(host.saved.gains[5], 0.5);
    await tapShown(tester, button('Lower by 0.5 dB'));
    expect(host.saved.gains[5], 0);
    expect(host.saved.preset, isNull);
  });

  testWidgets('a knob keeps the shape of its zone past the ceiling', (
    tester,
  ) async {
    const start = <double>[10, 6, 2, -2, 1, 1, 1, 0, 0, 0];
    final host = await openEqualizer(tester, state: _on(start, preset: 'rock'));
    final bass = find.byType(KKnob).first;
    await tester.ensureVisible(bass);
    await tester.pump();
    final top = tester.getCenter(bass);
    final scroll = tester.getTopLeft(bass).dy;
    // 6 dB up: the first band hits 12.
    final gesture = await turnKnob(tester, top, 6 * KKnob.pixelsPerUnit);
    await rest(tester);
    expect(host.heard.gains.sublist(0, 5), [12, 12, 8, 4, 1]);
    expect(host.writes, 0);
    // The page did not scroll under the finger.
    expect(tester.getTopLeft(bass).dy, scroll);
    // Back to 1 dB up: the shape is as before.
    await gesture.moveBy(const Offset(-5 * KKnob.pixelsPerUnit, 0));
    await tester.pump();
    await gesture.up();
    await settle(tester);
    expect(host.writes, 1);
    expect(host.saved.gains.sublist(0, 5), [11, 7, 3, -1, 1]);
    expect(host.saved.preset, isNull);
  });

  testWidgets('a knob the system takes back saves nothing', (tester) async {
    final host = await openEqualizer(tester);
    final knob = find.byType(KKnob).last;
    await tester.ensureVisible(knob);
    await tester.pump();
    final gesture = await turnKnob(tester, tester.getCenter(knob), 40);
    await rest(tester);
    expect(host.heard.gains[9], 5);
    await gesture.cancel();
    await settle(tester);
    expect(host.writes, 0);
    expect(host.heard.gains[9], 0);
  });

  testWidgets('the focus ring is for the keyboard, not for a press', (
    tester,
  ) async {
    await openEqualizer(tester, size: desktopSize);
    Finder rings() =>
        find.byWidgetPredicate((w) => w is KFocusRing && w.focused);
    await tester.tapAt(dotOf(tester, 4));
    await settle(tester);
    expect(rings(), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await settle(tester);
    expect(rings(), findsOneWidget);
  });
}
