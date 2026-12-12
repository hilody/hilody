import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/now_playing_auto_hide.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/now_playing_chrome.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/semantics_labels.dart';

Future<AutoHideController> _pump(
  WidgetTester tester, {
  bool reduceMotion = false,
}) async {
  final chrome = AutoHideController();
  addTearDown(chrome.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Scaffold(
          body: AutoHideRegion(
            controller: chrome,
            child: Column(
              children: [
                AutoHide(
                  controller: chrome,
                  child: const SizedBox(
                    height: 64,
                    child: Center(child: Text('header')),
                  ),
                ),
                const Expanded(child: SizedBox(key: ValueKey('body'))),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  return chrome;
}

double _opacity(WidgetTester tester) =>
    tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;

void main() {
  testWidgets('hides after 3 seconds without movement', (tester) async {
    final chrome = await _pump(tester);
    chrome.poke();
    await tester.pump(const Duration(milliseconds: 2900));
    expect(chrome.visible.value, isTrue);
    await tester.pump(const Duration(milliseconds: 200));
    expect(chrome.visible.value, isFalse);
    await tester.pump(const Duration(milliseconds: 300));
    expect(_opacity(tester), 0);
  });

  testWidgets('a pointer move shows it again and restarts the countdown', (
    tester,
  ) async {
    final chrome = await _pump(tester);
    chrome.poke();
    await tester.pump(const Duration(seconds: 4));
    expect(chrome.visible.value, isFalse);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 300));
    await mouse.moveTo(const Offset(320, 320));
    await tester.pump();
    expect(chrome.visible.value, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(chrome.visible.value, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(chrome.visible.value, isFalse);
    await mouse.removePointer();
  });

  testWidgets('pointer moves closer than 300 ms count as one', (tester) async {
    final chrome = await _pump(tester);
    chrome.poke();
    await tester.pump(const Duration(milliseconds: 2500));
    chrome.poke(throttled: true);
    await tester.pump(const Duration(milliseconds: 100));
    chrome.poke(throttled: true);
    await tester.pump(const Duration(milliseconds: 100));
    // The second move was ignored: only the first restarted the countdown.
    await tester.pump(const Duration(milliseconds: 2800));
    expect(chrome.visible.value, isFalse);
  });

  testWidgets('pinned: it stays until the pin is given back', (tester) async {
    final chrome = await _pump(tester);
    chrome.pin();
    await tester.pump(const Duration(seconds: 10));
    expect(chrome.visible.value, isTrue);
    chrome.unpin();
    await tester.pump(const Duration(milliseconds: 3100));
    expect(chrome.visible.value, isFalse);
  });

  testWidgets('the pointer resting on the header pins it', (tester) async {
    final chrome = await _pump(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 30));
    await tester.pump();
    await mouse.moveTo(const Offset(402, 30));
    await tester.pump(const Duration(seconds: 6));
    expect(chrome.visible.value, isTrue);
    await mouse.removePointer();
  });

  testWidgets('a hidden header ignores the pointer but keeps its place', (
    tester,
  ) async {
    final chrome = await _pump(tester);
    final before = tester.getTopLeft(find.byKey(const ValueKey('body')));
    chrome.poke();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getTopLeft(find.byKey(const ValueKey('body'))), before);
    expect(
      tester
          .widget<IgnorePointer>(
            find
                .descendant(
                  of: find.byType(AutoHide),
                  matching: find.byType(IgnorePointer),
                )
                .first,
          )
          .ignoring,
      isTrue,
    );
  });

  testWidgets('leaving the window hides it at once, unless pinned', (
    tester,
  ) async {
    final chrome = await _pump(tester);
    chrome.hideNow();
    expect(chrome.visible.value, isFalse);
    chrome.poke();
    chrome.pin();
    chrome.hideNow();
    expect(chrome.visible.value, isTrue);
  });

  testWidgets('leaving over a menu does not hide when the menu closes', (
    tester,
  ) async {
    final chrome = await _pump(tester);
    chrome.pin();
    chrome.hideNow();
    expect(chrome.visible.value, isTrue);
    chrome.unpin();
    await tester.pump();
    // Not at once: the usual countdown starts.
    expect(chrome.visible.value, isTrue);
    await tester.pump(const Duration(milliseconds: 3100));
    expect(chrome.visible.value, isFalse);
  });

  testWidgets('a touch shows the hidden chrome', (tester) async {
    final chrome = await _pump(tester);
    chrome.poke();
    await tester.pump(const Duration(seconds: 4));
    expect(chrome.visible.value, isFalse);
    await tester.tapAt(const Offset(300, 300));
    expect(chrome.visible.value, isTrue);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('reduced motion: no fade', (tester) async {
    final chrome = await _pump(tester, reduceMotion: true);
    chrome.poke();
    await tester.pump(const Duration(seconds: 4));
    expect(chrome.visible.value, isFalse);
    expect(
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).duration,
      Duration.zero,
    );
    expect(_opacity(tester), 0);
  });

  testWidgets('floating pins count apart from the pointer pin', (tester) async {
    final chrome = NowPlayingChrome();
    addTearDown(chrome.dispose);
    expect(chrome.hasFloating, isFalse);
    chrome.pin();
    expect(chrome.hasFloating, isFalse);
    chrome.pinFloating();
    chrome.pinFloating();
    expect(chrome.hasFloating, isTrue);
    chrome.unpinFloating();
    expect(chrome.hasFloating, isTrue);
    chrome.unpinFloating();
    expect(chrome.hasFloating, isFalse);
    // A stray extra release neither throws nor eats the pointer's pin.
    chrome.unpinFloating();
    await tester.pump(const Duration(seconds: 10));
    expect(chrome.visible.value, isTrue);
    chrome.unpin();
    await tester.pump(const Duration(seconds: 4));
    expect(chrome.visible.value, isFalse);
  });

  group('a held pointer', () {
    Future<AutoHideController> pumpPin(
      WidgetTester tester, {
      required bool present,
    }) async {
      final chrome = AutoHideController();
      addTearDown(chrome.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: present
                ? AutoHidePin(
                    controller: chrome,
                    holdPointer: true,
                    child: const SizedBox.expand(key: ValueKey('area')),
                  )
                : const SizedBox.expand(),
          ),
        ),
      );
      return chrome;
    }

    testWidgets('from the press to the release, wherever it goes', (
      tester,
    ) async {
      final chrome = await pumpPin(tester, present: true);
      expect(chrome.isHeld, isFalse);
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('area'))),
      );
      expect(chrome.isHeld, isTrue);
      await g.moveTo(const Offset(5000, 5000));
      expect(chrome.isHeld, isTrue);
      await g.up();
      expect(chrome.isHeld, isFalse);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('a cancelled pointer lets go', (tester) async {
      final chrome = await pumpPin(tester, present: true);
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('area'))),
      );
      await g.cancel();
      expect(chrome.isHeld, isFalse);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('the area leaving the tree under the pointer lets go', (
      tester,
    ) async {
      final chrome = await pumpPin(tester, present: true);
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('area'))),
      );
      expect(chrome.isHeld, isTrue);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox.expand())),
      );
      expect(chrome.isHeld, isFalse);
      await g.up();
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('leaving the window while held hides after the release', (
      tester,
    ) async {
      final chrome = await pumpPin(tester, present: true);
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('area'))),
      );
      chrome.hideNow();
      expect(chrome.visible.value, isTrue);
      await g.up();
      await tester.pump();
      expect(chrome.visible.value, isFalse);
    });

    testWidgets('a pointer move after leaving cancels the pending hide', (
      tester,
    ) async {
      final chrome = await pumpPin(tester, present: true);
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('area'))),
      );
      chrome.hideNow();
      chrome.pointerBack();
      await g.up();
      await tester.pump();
      expect(chrome.visible.value, isTrue);
      await tester.pump(const Duration(seconds: 4));
      expect(chrome.visible.value, isFalse);
    });
  });

  group('excludeWhenHidden', () {
    testWidgets('a hidden area is out of focus and semantics, shown again', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final chrome = AutoHideController();
      addTearDown(chrome.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AutoHide(
              controller: chrome,
              excludeWhenHidden: true,
              child: TextButton(onPressed: () {}, child: const Text('go')),
            ),
          ),
        ),
      );
      bool read() => semanticsLabels(tester).contains('go');

      expect(read(), isTrue);
      chrome.poke();
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 300));
      expect(read(), isFalse);
      Iterable<FocusNode> traversable() =>
          FocusScope.of(
            tester.element(find.byType(TextButton)),
          ).traversalDescendants.where(
            (n) =>
                n.context?.findAncestorWidgetOfExactType<TextButton>() != null,
          );
      expect(traversable(), isEmpty);
      chrome.poke();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(read(), isTrue);
      expect(traversable(), isNotEmpty);
      await tester.pump(const Duration(seconds: 4));
      handle.dispose();
    });
  });
}
