import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/shell/ui/held_theme.dart';
// What material_ui builds on; only to read and set it here.
// ignore: depend_on_referenced_packages
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTheme;
import 'package:material_ui/material_ui.dart';

import 'support/player_panel_harness.dart';

const _row = 'Library row 12';

Element _libraryRow(WidgetTester tester) =>
    tester.element(find.text(_row, skipOffstage: false));

Element _page(WidgetTester tester) =>
    tester.element(find.byType(MobileNowPlaying, skipOffstage: false));

Brightness _theme(Element element) => Theme.of(element).brightness;

Brightness? _cupertino(Element element) =>
    CupertinoTheme.of(element).brightness;

/// The widgets rebuilt under the held layer around [inside] by the next frame.
Future<List<String>> _rebuiltByOneFrame(
  WidgetTester tester,
  Element inside,
) async {
  late Element held;
  inside.visitAncestorElements((ancestor) {
    if (ancestor.widget is! HeldTheme) return true;
    held = ancestor;
    return false;
  });
  final rebuilt = <Widget>[];
  debugOnRebuildDirtyWidget = (element, _) {
    element.visitAncestorElements((ancestor) {
      if (ancestor != held) return true;
      // The wrappers that hand the old themes down again are not the screen.
      if (element.widget is! InheritedTheme &&
          element.widget.runtimeType.toString() != '_CaptureAll' &&
          element.widget is! Theme &&
          element.widget is! CupertinoTheme) {
        rebuilt.add(element.widget);
      }
      return false;
    });
  };
  await tester.pump();
  debugOnRebuildDirtyWidget = null;
  return [for (final widget in rebuilt) '${widget.runtimeType}'];
}

void main() {
  late ValueNotifier<Brightness> brightness;
  late ScrollController scroll;

  Future<void> pump(WidgetTester tester) async {
    brightness = ValueNotifier(Brightness.light);
    scroll = ScrollController();
    addTearDown(brightness.dispose);
    addTearDown(scroll.dispose);
    await pumpPlayerPanel(
      tester,
      brightness: brightness,
      libraryScroll: scroll,
    );
    scroll.jumpTo(640);
    await tester.pump();
  }

  testWidgets('a screen under Now Playing keeps its theme for the frame of the '
      'change and has the new one in the next', (tester) async {
    await pump(tester);
    await openNowPlaying(tester);
    final row = _libraryRow(tester);

    brightness.value = Brightness.dark;
    final rebuilt = await _rebuiltByOneFrame(tester, row);
    expect(rebuilt, isEmpty);
    expect(_theme(row), Brightness.light);
    expect(_cupertino(row), Brightness.light);
    // The page in sight follows at once.
    expect(_theme(_page(tester)), Brightness.dark);

    await tester.pump();
    expect(_theme(row), Brightness.dark);
    expect(_cupertino(row), Brightness.dark);
    expect(scroll.offset, 640);
    expect(_libraryRow(tester), same(row));
  });

  // The theme changes and, with no frame in between, something shows the
  // screen: no frame with any of it in sight may have the old theme.
  for (final (name, show) in <(String, Future<void> Function(WidgetTester))>[
    ('the page closing', (tester) async => collapsePlayer(tester)),
    (
      'the system Back',
      (tester) async => expect(await tester.binding.handlePopRoute(), isTrue),
    ),
    (
      'a drag down',
      (tester) async {
        final gesture = await tester.startGesture(const Offset(196, 200));
        await gesture.moveBy(const Offset(0, 40));
        await gesture.moveBy(const Offset(0, 160));
        addTearDown(gesture.up);
      },
    ),
    (
      'a turn of the phone and the page closing',
      (tester) async {
        tester.view.physicalSize = const Size(873, 393);
        await tester.pump();
        collapsePlayer(tester);
      },
    ),
  ]) {
    testWidgets('a screen shown by $name has the new theme', (tester) async {
      await pump(tester);
      await openNowPlaying(tester);
      final row = _libraryRow(tester);

      brightness.value = Brightness.dark;
      await show(tester);
      var seen = 0;
      for (var frame = 0; frame < 4; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (panelState(tester).value >= 1) continue;
        seen++;
        expect(_theme(row), Brightness.dark);
        expect(_cupertino(row), Brightness.dark);
      }
      expect(seen, isPositive);
      await settlePanel(tester);
    });
  }

  testWidgets(
    'under the lyrics screen both screens take a frame each, and only '
    'the last of several changes',
    (tester) async {
      await pump(tester);
      await openNowPlaying(tester);
      tester
          .widget<MobileNowPlaying>(find.byType(MobileNowPlaying))
          .onOpenLyrics!();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final row = _libraryRow(tester);
      final page = _page(tester);

      brightness.value = Brightness.dark;
      expect(await _rebuiltByOneFrame(tester, page), isEmpty);
      expect(_theme(row), Brightness.light);
      expect(_theme(page), Brightness.light);

      // Back to light before either screen took the dark one.
      brightness.value = Brightness.light;
      expect(await _rebuiltByOneFrame(tester, row), isEmpty);
      brightness.value = Brightness.dark;
      await tester.pump();
      expect(_theme(row), Brightness.light);
      expect(_theme(page), Brightness.light);

      await tester.pump();
      expect(_theme(row), Brightness.dark);
      expect(_theme(page), Brightness.light);
      await tester.pump();
      expect(_theme(page), Brightness.dark);
      expect(_cupertino(page), Brightness.dark);
      expect(scroll.offset, 640);
    },
  );

  testWidgets('the page under the queue of a phone is held too', (
    tester,
  ) async {
    await pump(tester);
    await openNowPlaying(tester);
    tester.widget<MobileNowPlaying>(find.byType(MobileNowPlaying)).onQueue!();
    await settlePanel(tester);
    final page = _page(tester);

    brightness.value = Brightness.dark;
    expect(await _rebuiltByOneFrame(tester, page), isEmpty);
    expect(_theme(page), Brightness.light);
    await tester.pump();
    await tester.pump();
    expect(_theme(page), Brightness.dark);
  });
}
