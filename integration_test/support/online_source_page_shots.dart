import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/ui/rows/online_song_row.dart';
import 'package:material_ui/material_ui.dart';

import 'online_search_shots.dart';

export 'online_search_shots.dart';

/// Pumps real time in small steps (the live binding): a retry countdown
/// ticks forever, so the page never "settles".
Future<void> pumpFor(WidgetTester tester, [int ms = 600]) async {
  for (var spent = 0; spent < ms; spent += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Pumps until [finder] finds something or [timeout] passes.
Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final stop = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(stop)) {
      throw TestFailure('did not find $finder within $timeout');
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A screenshot named `<shell>/source-<name>-<light|dark>.png`.
class PageShots {
  PageShots(this.tester, this.shell, this.brightness);

  final WidgetTester tester;
  final ShotShell shell;
  final Brightness brightness;

  Future<void> call(String name) =>
      saveShot(tester, shell, brightness, 'source-$name');
}

Finder get songRows => find.byType(OnlineSongRow);

/// The vertical list of the tab on screen.
Finder get tabScroll => find.byType(CustomScrollView).hitTestable().first;

Future<void> scrollTab(WidgetTester tester, double dy) async {
  await tester.fling(tabScroll, Offset(0, dy), 3000);
  await pumpFor(tester, 400);
}

Future<void> tapTab(WidgetTester tester, String title) async {
  await tester.ensureVisible(find.text(title));
  await tester.pump();
  await tester.tap(find.text(title));
  await pumpFor(tester, 400);
}

/// F5, the desktop refresh key.
Future<void> pressRefresh(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.f5);
  await pumpFor(tester, 600);
}
