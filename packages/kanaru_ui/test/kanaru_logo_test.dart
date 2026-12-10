import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/src/widgets/kanaru_logo.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child, {Color seed = Colors.teal}) => MaterialApp(
  theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: seed)),
  home: Center(child: child),
);

KanaruLogoPainter _painter(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.descendant(
      of: find.byType(KanaruLogo),
      matching: find.byType(CustomPaint),
    ),
  );
  return paint.painter! as KanaruLogoPainter;
}

void _expectRect(Rect actual, Rect expected) {
  expect(actual.left, closeTo(expected.left, 0.01));
  expect(actual.top, closeTo(expected.top, 0.01));
  expect(actual.right, closeTo(expected.right, 0.01));
  expect(actual.bottom, closeTo(expected.bottom, 0.01));
}

void main() {
  testWidgets('takes a square of the given size', (tester) async {
    await tester.pumpWidget(_host(const KanaruLogo(size: 40)));
    expect(tester.getSize(find.byType(KanaruLogo)), const Size(40, 40));
  });

  test('colors are the fixed icon colors', () {
    expect(KanaruLogoColors.background, const Color(0xFF1B1F2A));
    expect(KanaruLogoColors.stem, const Color(0xFFFFFFFF));
    expect(KanaruLogoColors.play, const Color(0xFFFFB4A2));
  });

  testWidgets('does not change with the theme', (tester) async {
    await tester.pumpWidget(_host(const KanaruLogo(size: 24)));
    final teal = _painter(tester);
    await tester.pumpWidget(
      _host(const KanaruLogo(size: 24), seed: Colors.red),
    );
    expect(_painter(tester), same(teal));
    expect(teal.shouldRepaint(const KanaruLogoPainter()), isFalse);
  });

  test('background is the full rounded square', () {
    _expectRect(
      kanaruLogoBackground(128).getBounds(),
      const Rect.fromLTRB(0, 0, 128, 128),
    );
    final path = kanaruLogoBackground(128);
    expect(path.contains(const Offset(1, 1)), isFalse);
    expect(path.contains(const Offset(64, 64)), isTrue);
    expect(kanaruLogoBackground(64).contains(const Offset(0.5, 0.5)), isFalse);
  });

  test('stem bounds follow the SVG and scale with size', () {
    _expectRect(
      kanaruLogoStems(128).getBounds(),
      const Rect.fromLTRB(26, 28, 102, 100),
    );
    _expectRect(
      kanaruLogoStems(64).getBounds(),
      const Rect.fromLTRB(13, 14, 51, 50),
    );
  });

  test('two separate rounded stems', () {
    final stems = kanaruLogoStems(128);
    expect(stems.contains(const Offset(34, 64)), isTrue);
    expect(stems.contains(const Offset(94, 64)), isTrue);
    // The space between the stems is open.
    expect(stems.contains(const Offset(44, 64)), isFalse);
    expect(stems.contains(const Offset(64, 64)), isFalse);
    expect(stems.contains(const Offset(84, 64)), isFalse);
    // Rounded ends: the square corners are cut off, the end centres stay.
    expect(stems.contains(const Offset(26.5, 28.5)), isFalse);
    expect(stems.contains(const Offset(101.5, 99.5)), isFalse);
    expect(stems.contains(const Offset(34, 28.5)), isTrue);
    expect(stems.contains(const Offset(94, 99.5)), isTrue);
  });

  test('play triangle sits between the stems with rounded corners', () {
    final play = kanaruLogoPlay(128);
    final stems = kanaruLogoStems(128);
    expect(play.contains(const Offset(65, 64)), isTrue);
    // Flat left side at x = 51, clear of both stems.
    expect(play.contains(const Offset(51.5, 64)), isTrue);
    expect(play.contains(const Offset(50.5, 64)), isFalse);
    for (final gap in const [Offset(46, 64), Offset(83, 64)]) {
      expect(play.contains(gap), isFalse);
      expect(stems.contains(gap), isFalse);
    }
    // Sharp corners would reach these points; the arcs round them off.
    expect(play.contains(const Offset(82.5, 64)), isFalse);
    expect(play.contains(const Offset(51.5, 40)), isFalse);
    expect(play.contains(const Offset(51.5, 88)), isFalse);
    // Probes inside each arc's bulge: a flipped arc direction misses them.
    // The tip arc bulges to x = 80.93.
    expect(play.contains(const Offset(80.5, 64)), isTrue);
    expect(play.contains(const Offset(81.3, 64)), isFalse);
    expect(play.contains(const Offset(53, 44.5)), isTrue);
    expect(play.contains(const Offset(53, 83.5)), isTrue);
  });

  test('geometry and colors match the scalable SVG icon', () {
    // Walk up from this test file (not the cwd) to the repo root.
    var root = File.fromUri(Platform.script).parent;
    while (!Directory('${root.path}/packaging').existsSync()) {
      final up = root.parent;
      if (up.path == root.path) fail('repo root with packaging/ not found');
      root = up;
    }
    final svg = File(
      '${root.path}/packaging/linux/icons/hicolor/scalable/apps/'
      'io.github.hilody.hilody.svg',
    ).readAsStringSync();
    for (final literal in [
      'rx="30"',
      'fill="#1B1F2A"',
      'x="26" y="28" width="16" height="72" rx="8"',
      'x="86" y="28" width="16" height="72" rx="8"',
      'fill="#FFFFFF"',
      'd="M51 47.5 A4.5 4.5 0 0 1 57.8 43.6 L78.8 59.8 '
          'A5.2 5.2 0 0 1 78.8 68.2 L57.8 84.4 '
          'A4.5 4.5 0 0 1 51 80.5 Z"',
      'fill="#FFB4A2"',
    ]) {
      expect(svg, contains(literal));
    }
    expect(KanaruLogoColors.background, const Color(0xFF1B1F2A));
    expect(KanaruLogoColors.stem, const Color(0xFFFFFFFF));
    expect(KanaruLogoColors.play, const Color(0xFFFFB4A2));
  });

  testWidgets('announces the label when given, else is excluded', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const KanaruLogo(size: 24, semanticLabel: 'Hilody')),
    );
    expect(find.bySemanticsLabel('Hilody'), findsOneWidget);

    await tester.pumpWidget(_host(const KanaruLogo(size: 24)));
    expect(find.bySemanticsLabel('Hilody'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(KanaruLogo),
        matching: find.byType(ExcludeSemantics),
      ),
      findsOneWidget,
    );
  });
}
