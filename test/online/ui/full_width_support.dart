import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

/// Window widths of the desktop shell the pages are checked at.
const desktopWidths = [1200.0, 1440.0, 1920.0];

/// The gutter of the desktop pages, from the mockup spec (24), written here
/// on purpose: the tests must not read it from the code they check.
const gutter = 24.0;

/// The box that holds every match of [f].
Rect unionOf(WidgetTester tester, Finder f) {
  Rect? out;
  for (var i = 0; i < f.evaluate().length; i++) {
    final r = tester.getRect(f.at(i));
    out = out == null ? r : out.expandToInclude(r);
  }
  return out!;
}

/// How many of [f] sit on the first one's row.
int firstRowCount(WidgetTester tester, Finder f) {
  final top = tester.getTopLeft(f.first).dy;
  var n = 0;
  for (var i = 0; i < f.evaluate().length; i++) {
    if ((tester.getTopLeft(f.at(i)).dy - top).abs() < 1) n++;
  }
  return n;
}

/// The left edge of the first square cover (size [side]) inside [within].
double coverLeft(WidgetTester tester, Finder within, double side) {
  var best = double.infinity;
  final boxes = find.descendant(of: within, matching: find.byType(SizedBox));
  for (var i = 0; i < boxes.evaluate().length; i++) {
    final r = tester.getRect(boxes.at(i));
    if ((r.width - side).abs() < 0.5 && (r.height - side).abs() < 0.5) {
      best = math.min(best, r.left);
    }
  }
  return best;
}

/// Whether [f] is centred in a window of [width], to a pixel.
void expectCentred(WidgetTester tester, Finder f, double width) {
  final r = unionOf(tester, f);
  expect((r.left + r.right) / 2, closeTo(width / 2, 1));
}

/// Width of the first grey title bar on screen.
double firstTitleBar(WidgetTester tester) => tester
    .getSize(
      find
          .descendant(
            of: find.byType(KSkeletonLine).first,
            matching: find.byType(FractionallySizedBox),
          )
          .first,
    )
    .width;
