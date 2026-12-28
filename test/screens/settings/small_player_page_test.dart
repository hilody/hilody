import 'dart:ui' show Size, Tristate;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/bubble_player.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/memory_settings_store.dart';
import 'support/settings_host.dart';

const _tall = Size(400, 1600);
const _hideKey = 'appearance.bubble_hide_after';
const _fadeKey = 'appearance.bubble_fade';

Future<SettingsHarness> _pump(
  WidgetTester tester, {
  Map<String, Object> stored = const {},
  Size size = _tall,
  double textScale = 1,
}) async {
  final store = MemorySettingsStore();
  await store.write('appearance.small_player', 'bubble');
  for (final entry in stored.entries) {
    await store.write(entry.key, entry.value);
  }
  return pumpSettings(
    tester,
    location: SettingsPaths.smallPlayer,
    size: size,
    textScale: textScale,
    store: store,
  );
}

Finder _segment(String name) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == name);

/// Hide delay first, fade second.
Finder _slider(int index) => find.byType(KSlider).at(index);

void main() {
  testWidgets('the row is on the phone only, names the style and opens the '
      'page', (tester) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.appearance,
      size: _tall,
    );
    expect(
      tester.getCenter(find.text('Mini player')).dy,
      greaterThan(tester.getCenter(find.text('Seek bar')).dy),
    );
    expect(find.text('Card'), findsOneWidget);
    await h.store.write('appearance.small_player', 'bubble');
    await tester.pumpAndSettle();
    expect(find.text('Bubble'), findsOneWidget);
    expect(find.text('Card'), findsNothing);
    await tester.tap(find.text('Mini player'));
    await tester.pumpAndSettle();
    expect(
      h.router.routerDelegate.currentConfiguration.last.matchedLocation,
      SettingsPaths.smallPlayer,
    );
  });

  testWidgets('no row on the desktop', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.appearance,
      size: const Size(1400, 1600),
    );
    expect(find.text('Seek bar'), findsOneWidget);
    expect(find.text('Mini player'), findsNothing);
  });

  testWidgets('the two cards draw a docked card and a floating pill', (
    tester,
  ) async {
    await _pump(tester);
    final primary = Theme.of(tester.element(find.byType(KSlider).first))
        .colorScheme
        .primary;
    final blocks = find.descendant(
      of: find.byType(ColoredBox),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).color == primary,
      ),
    );
    expect(blocks, findsNWidgets(2));
    // Card first: across the whole picture, the pill 64 wide.
    expect(tester.getSize(blocks.at(0)).width, greaterThan(100));
    expect(tester.getSize(blocks.at(1)).width, 64);
  });

  testWidgets('Card hides the bubble block, Bubble brings it back', (
    tester,
  ) async {
    final h = await _pump(tester);
    expect(find.text('Tuck away after'), findsOneWidget);
    await tester.tap(find.text('Card'));
    await tester.pumpAndSettle();
    expect(h.store.read('appearance.small_player'), 'card');
    expect(find.text('Tuck away after').hitTestable(), findsNothing);
    expect(find.byType(KSlider).hitTestable(), findsNothing);
    await tester.tap(find.text('Bubble'));
    await tester.pumpAndSettle();
    expect(h.store.read('appearance.small_player'), 'bubble');
    expect(find.text('Tuck away after').hitTestable(), findsOneWidget);
  });

  testWidgets('each button set is stored, and a hold elsewhere shows here', (
    tester,
  ) async {
    final h = await _pump(tester);
    final handle = tester.ensureSemantics();
    for (final (label, name) in [
      ('Play, next, close', 'next'),
      ('Previous, play, next, close', 'both'),
      ('Play, close', 'none'),
    ]) {
      await tester.tap(_segment(label));
      await tester.pumpAndSettle();
      expect(h.store.read('appearance.bubble_buttons'), name);
    }
    await h.store.write('appearance.bubble_buttons', 'both');
    await tester.pumpAndSettle();
    expect(
      tester.semantics
          .find(find.bySemanticsLabel('Previous, play, next, close'))
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    handle.dispose();
  });

  testWidgets('every step of both sliders is shown and stored from the keys', (
    tester,
  ) async {
    final h = await _pump(tester, stored: {_hideKey: 2, _fadeKey: 0});
    Future<void> step(String shown) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text(shown), findsAtLeastNWidgets(1), reason: shown);
    }

    Future<void> focus(int slider) async {
      // A click on the thumb of the lowest value changes nothing.
      await tester.tapAt(
        tester.getRect(_slider(slider)).centerLeft + const Offset(10, 0),
      );
      await tester.pumpAndSettle();
    }

    await focus(0);
    for (final seconds in [3, 4, 5, 7, 10, 15]) {
      await step('$seconds seconds');
      expect(h.store.read(_hideKey), seconds);
    }
    await step('Never');
    expect(h.store.read(_hideKey), 0);

    await focus(1);
    for (var percent = 10; percent <= 80; percent += 10) {
      await step('$percent %');
      expect(h.store.read(_fadeKey), percent);
    }
  });

  testWidgets('a drag shows the value and stores it only when let go', (
    tester,
  ) async {
    final h = await _pump(tester);
    for (final (slider, key, shown, stored) in [
      (0, _hideKey, 'Never', 0),
      (1, _fadeKey, '80 %', 80),
    ]) {
      final before = h.store.read(key);
      final gesture = await tester.startGesture(
        tester.getCenter(_slider(slider)),
      );
      // The first move only starts the drag.
      await gesture.moveBy(const Offset(30, 0));
      await gesture.moveBy(const Offset(400, 0));
      await tester.pump();
      expect(find.text(shown), findsAtLeastNWidgets(1));
      expect(h.store.read(key), before);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.store.read(key), stored);
    }
  });

  testWidgets('a held finger that scrolls the page from a slider changes '
      'nothing', (tester) async {
    final h = await _pump(tester, size: const Size(400, 400));
    for (final slider in [0, 1]) {
      await tester.ensureVisible(_slider(slider));
      await tester.pumpAndSettle();
      final start = tester.getCenter(_slider(slider));
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 150));
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(0, 20));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(_slider(slider)).dy, greaterThan(start.dy));
    }
    expect(h.store.read(_hideKey), isNull);
    expect(h.store.read(_fadeKey), isNull);
  });

  testWidgets('the cover turns by default; turned off, the row about the '
      'tucked pill goes', (tester) async {
    final h = await _pump(tester);
    const turn = 'Turn the cover while playing', tucked = 'Also while tucked';
    await tester.tap(find.text(tucked));
    await tester.pumpAndSettle();
    expect(h.store.read('appearance.bubble_turn_tucked'), isFalse);
    expect(h.store.read('appearance.bubble_turn'), isNull);
    await tester.tap(find.text(turn));
    await tester.pumpAndSettle();
    expect(h.store.read('appearance.bubble_turn'), isFalse);
    expect(find.text(tucked).hitTestable(), findsNothing);
    await tester.tap(find.text(turn));
    await tester.pumpAndSettle();
    expect(find.text(tucked).hitTestable(), findsOneWidget);
  });

  testWidgets('a stored value between two steps shows the nearest', (
    tester,
  ) async {
    await _pump(tester, stored: {_hideKey: 8, _fadeKey: 33});
    expect(find.text('7 seconds'), findsOneWidget);
    expect(find.text('30 %'), findsOneWidget);
  });

  testWidgets('screen readers get each slider by name with its value', (
    tester,
  ) async {
    await _pump(tester);
    final handle = tester.ensureSemantics();
    for (final (label, value, next) in [
      ('Tuck away after', '3 seconds', '4 seconds'),
      ('Fade when tucked', '40 %', '50 %'),
    ]) {
      final node = tester.semantics.find(find.bySemanticsLabel(label));
      expect(node.value, value);
      expect(node.increasedValue, next);
    }
    handle.dispose();
  });

  testWidgets('the ⓘ opens the five gestures, each apart', (tester) async {
    await _pump(tester);
    expect(find.textContaining('Push into the edge'), findsNothing);
    await tester.tap(find.byType(KHelpIcon));
    await tester.pumpAndSettle();
    expect(find.text('Gestures'), findsOneWidget);
    final lines = tester
        .widget<Text>(find.textContaining('Push into the edge'))
        .data!
        .split('\n\n');
    expect(lines.map((l) => l.split(':').first), [
      'Hold the cover',
      'Tap the cover',
      'Drag',
      'Push into the edge',
      '✕',
    ]);
  });

  testWidgets('with nothing playing there is no pill and the page works', (
    tester,
  ) async {
    final h = await _pump(tester);
    expect(find.byType(BubblePlayer), findsNothing);
    expect(h.container.read(hasCurrentTrackProvider), isFalse);
    await tester.drag(_slider(1), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(h.store.read(_fadeKey), 80);
    expect(tester.takeException(), isNull);
  });

  testWidgets('holds at 200 % text on a 360 wide screen', (tester) async {
    await _pump(tester, size: const Size(360, 3000), textScale: 2);
    expect(find.byType(KSlider), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
