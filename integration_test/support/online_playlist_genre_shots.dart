import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'online_detail_steps.dart';

export 'online_search_shots.dart'
    show ShotShell, desktopShell, liveEnabled, mobileShell, modeName;
export 'online_detail_steps.dart'
    show closeOverlay, iconTip, l10n, pumpFor, pumpUntilFound, songRows;

/// Screenshots of the self-check: `<SHOT_DIR>/<shell>-<light|dark>-<name>.png`
/// (`<name>` = `<item>-<state>`). Without `SHOT_DIR` the PNG is printed as
/// `KSHOT` lines (the phone run). A failed capture is logged and never fails
/// the check: shots are for comparing with the mockup by eye.
class PgShots {
  PgShots(this.tester, this.shell, this.brightness);

  final WidgetTester tester;
  final ShotShell shell;
  final Brightness brightness;

  bool get desktop => shell.name == 'desktop';

  String get prefix => '${shell.name}-${modeName(brightness)}';

  Future<void> call(String name) async {
    final file = '$prefix-$name';
    await tester.pump(const Duration(milliseconds: 400));
    try {
      final view = tester.binding.renderViews.first;
      final layer = view.debugLayer! as OffsetLayer;
      final data = await tester.runAsync(() async {
        final image = await layer.toImage(Offset.zero & view.size);
        return image.toByteData(format: ui.ImageByteFormat.png);
      });
      final png = data!.buffer.asUint8List();
      final root = shotDir;
      if (root != null) {
        Directory(root).createSync(recursive: true);
        File('$root/$file.png').writeAsBytesSync(png);
        return;
      }
      final b64 = base64Encode(png);
      const chunk = 900;
      for (var i = 0; i * chunk < b64.length; i++) {
        final end = (i + 1) * chunk;
        // ignore: avoid_print
        print(
          'KSHOT $file $i '
          '${b64.substring(i * chunk, end > b64.length ? b64.length : end)}',
        );
      }
      // ignore: avoid_print
      print('KSHOT $file END');
    } on Object catch (e) {
      debugPrint('screenshot $file failed: ${e.runtimeType}');
    }
  }
}

/// The topmost vertical list on screen (a tab, a detail page, a Xem tất cả
/// page).
Finder get topScroll => find
    .byWidgetPredicate(
      (w) => w is CustomScrollView && w.scrollDirection == Axis.vertical,
    )
    .hitTestable()
    .last;

Future<void> scrollBy(WidgetTester tester, double dy) async {
  await tester.fling(topScroll, Offset(0, dy), 3000, warnIfMissed: false);
  await pumpFor(tester, 500);
}

/// Scrolls the topmost list to its end (a paging list loads on the way).
Future<void> scrollToEnd(WidgetTester tester, {int flings = 8}) async {
  for (var i = 0; i < flings; i++) {
    await scrollBy(tester, -4000);
  }
}

/// Scrolls the topmost list back to its start.
Future<void> scrollToStart(WidgetTester tester, {int flings = 8}) async {
  for (var i = 0; i < flings; i++) {
    await scrollBy(tester, 4000);
  }
}

/// Scrolls until [target] is on screen, then taps it.
Future<void> tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target.first);
  await tester.pump();
  await tester.tap(target.first);
  await pumpFor(tester, 400);
}

/// Opens the menu of [target] the way the shell does: right click on the
/// desktop, long press on the phone.
Future<void> openMenuOf(
  WidgetTester tester,
  PgShots shot,
  Finder target,
) async {
  await tester.ensureVisible(target.first);
  await tester.pump();
  if (shot.desktop) {
    await tester.tap(target.first, buttons: kSecondaryButton);
  } else {
    await tester.longPress(target.first);
  }
  await pumpFor(tester, 500);
}

/// Scrolls the topmost list in small drags (down, then up) until [target] is built, then
/// brings it on screen (a lazy list builds only what is near the viewport, so
/// a fling can jump past a section without ever building its title).
Future<void> scrollUntilFound(WidgetTester tester, Finder target) async {
  // Down first; a page left scrolled further down than [target] is then
  // searched upwards.
  for (final dy in const [-250.0, 250.0]) {
    for (var i = 0; i < 60 && target.evaluate().isEmpty; i++) {
      await tester.drag(topScroll, Offset(0, dy), warnIfMissed: false);
      await pumpFor(tester, 250);
    }
  }
  if (target.evaluate().isEmpty) {
    throw TestFailure('did not scroll to $target');
  }
  await tester.ensureVisible(target.first);
  await pumpFor(tester, 300);
}
