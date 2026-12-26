import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const _insets = [0.0, 24.0, 34.0, 48.0];
const _card = NowPlayingLyricsKind.card;
const _under = NowPlayingLyricsKind.under;
const _title = NowPlayingLyricsKind.title;

/// Per chosen kind and window: drawn kind, cover side the texts are placed
/// by, deck row and picture height, at the four bottom insets. Status bar 24.
const _table = [
  (
    _card,
    Size(360, 640),
    [
      (_card, 223, 46, 271),
      (_card, 199, 46, 247),
      (_card, 189, 46, 237),
      (_card, 175, 46, 223),
    ],
  ),
  (
    _card,
    Size(360, 800),
    [
      (_card, 285, 144, 333),
      (_card, 261, 144, 309),
      (_card, 256, 139, 304),
      (_card, 256, 125, 304),
    ],
  ),
  (
    _card,
    Size(393, 873),
    [
      (_card, 329, 173, 377),
      (_card, 329, 149, 377),
      (_card, 324, 144, 372),
      (_card, 310, 144, 358),
    ],
  ),
  (
    _card,
    Size(412, 915),
    [
      (_card, 348, 176, 396),
      (_card, 348, 172, 396),
      (_card, 348, 162, 396),
      (_card, 348, 148, 396),
    ],
  ),
  (
    _card,
    Size(800, 1280),
    [
      (_card, 420, 157, 800),
      (_card, 420, 133, 800),
      (_card, 420, 123, 800),
      (_card, 420, 109, 800),
    ],
  ),
  (
    _under,
    Size(360, 800),
    [
      (_under, 287, 46, 335),
      (_under, 263, 46, 311),
      (_under, 253, 46, 301),
      (_under, 239, 46, 287),
    ],
  ),
  (
    _under,
    Size(393, 873),
    [
      (_under, 324, 82, 372),
      (_under, 300, 82, 348),
      (_under, 290, 82, 338),
      (_under, 312, 46, 360),
    ],
  ),
  (
    _under,
    Size(412, 915),
    [
      (_under, 348, 100, 396),
      (_under, 342, 82, 390),
      (_under, 332, 82, 380),
      (_under, 318, 82, 366),
    ],
  ),
  (
    _title,
    Size(360, 800),
    [
      (_title, 283, 82, 331),
      (_title, 259, 82, 307),
      (_title, 285, 46, 333),
      (_title, 271, 46, 319),
    ],
  ),
  (
    _title,
    Size(393, 873),
    [
      (_title, 329, 109, 377),
      (_title, 329, 85, 377),
      (_title, 322, 82, 370),
      (_title, 308, 82, 356),
    ],
  ),
  (
    _title,
    Size(412, 915),
    [
      (_title, 348, 132, 396),
      (_title, 348, 108, 396),
      (_title, 348, 98, 396),
      (_title, 348, 84, 396),
    ],
  ),
];

NowPlayingLayout _layout(
  Size size,
  NowPlayingLyricsKind chosen,
  double inset,
) => nowPlayingLayout(
  width: size.width,
  height: size.height - 24,
  bottomInset: inset,
  screenHeight: size.height,
  below: 288,
  line: 88,
  titleLine: 56,
  deck: 73,
  cardRow: (want: 144, min: 96),
  blockRow: (want: 82, min: 78),
  chosen: chosen,
  bleed: true,
  topInset: 24,
);

Widget _page() => MaterialApp(
  theme: buildHilodyTheme(brightness: Brightness.light),
  home: Scaffold(
    body: NowPlayingScrollPage(
      bleed: true,
      scrim: const Color(0xFF000000),
      reservedBelow: 288,
      lyrics: NowPlayingLyricsKind.card,
      cover: (context, budget, drawn) => NowPlayingCoverBox(
        heightBudget: budget,
        builder: (context, side) => const SizedBox.expand(key: ValueKey('art')),
      ),
      line: const SizedBox(),
      lineHeight: 88,
      title: const SizedBox(key: ValueKey('the title'), height: 48),
      below: const SizedBox(height: 240),
      deck: (context, drawn, row) => const SizedBox(height: 73),
      deckHeight: 73,
    ),
  ),
);

void main() {
  for (final (chosen, size, cells) in _table) {
    test('${chosen.name} at ${size.width} x ${size.height}', () {
      for (var i = 0; i < _insets.length; i++) {
        final got = _layout(size, chosen, _insets[i]);
        expect(got.gap, 8);
        expect(
          (got.lyrics, got.side, got.row, got.picture),
          cells[i],
          reason: 'bottom inset ${_insets[i]}',
        );
      }
    });
  }

  test('a picture grown on a wide window stops at 63 % of its height and at '
      'what the blocks under it need', () {
    NowPlayingLayout wide(double height, double below) => nowPlayingLayout(
      width: 800,
      height: height - 24,
      bottomInset: 0,
      screenHeight: height,
      below: below,
      line: 88,
      titleLine: 56,
      deck: 73,
      cardRow: (want: 144, min: 96),
      chosen: _card,
      bleed: true,
      topInset: 24,
    );
    expect(wide(900, 200).picture, 567);
    // 1280 less the blocks, the compact deck and the gap over them.
    final tight = wide(1280, 500);
    expect((tight.picture, tight.row), (699, 46));
  });

  test('the square cover has no picture', () {
    final got = nowPlayingLayout(
      width: 393,
      height: 849,
      bottomInset: 0,
      screenHeight: 873,
      below: 288,
      line: 88,
      titleLine: 56,
      deck: 73,
    );
    expect(got.picture, 0);
  });

  testWidgets('the fade is clear at its top and the ground at its bottom', (
    tester,
  ) async {
    const boundary = ValueKey('boundary');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        home: const Center(
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox(
              width: 100,
              height: 100,
              child: CoverTintBackground(
                palette: null,
                base: Color(0xFF00FF00),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: Color(0xFFFF0000)),
                    KGroundFade(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      final render = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundary),
      );
      final image = await render.toImage();
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      (int, int) at(int y) => (
        data.getUint8((y * 100 + 50) * 4),
        data.getUint8((y * 100 + 50) * 4 + 1),
      );
      expect(at(1).$1, greaterThan(240));
      expect(at(50).$1, inInclusiveRange(100, 155));
      // The design's curve: 10 %, 50 % and 90 % covered at 0.81, 0.885 and
      // 0.96 of a picture whose fade starts at 0.77.
      expect(at(17).$2, inInclusiveRange(17, 36));
      expect(at(82).$2, inInclusiveRange(219, 240));
      expect(at(98).$2, greaterThan(240));
      image.dispose();
    });
  });

  testWidgets('a sideways fade is clear at the left, the ground at the right', (
    tester,
  ) async {
    const boundary = ValueKey('boundary');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        home: const Center(
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox(
              width: 100,
              height: 100,
              child: CoverTintBackground(
                palette: null,
                base: Color(0xFF00FF00),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: Color(0xFFFF0000)),
                    KGroundFade(axis: Axis.horizontal),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final render = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundary),
      );
      final image = await render.toImage();
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      int red(int x, int y) => data.getUint8((y * 100 + x) * 4);
      expect(red(1, 50), greaterThan(240));
      expect(red(98, 50), lessThan(20));
      // The same down the whole edge: the fade runs sideways only.
      expect(red(98, 2), lessThan(20));
      expect(red(1, 97), greaterThan(240));
      image.dispose();
    });
  });

  testWidgets('the page draws the picture from the top, over no text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 873);
    tester.view.viewPadding = const FakeViewPadding(top: 24);
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_page());
    final art = tester.getRect(find.byKey(const ValueKey('art')));
    final title = tester.getRect(find.byKey(const ValueKey('the title')));
    expect((art.left, art.top, art.width), (0, 0, 393));
    // The square cover would end where the title's gap starts.
    expect(title.top, art.bottom + 8);
    final fade = tester.getRect(find.byType(KGroundFade));
    expect(fade.bottom, closeTo(art.bottom, 1));
    expect(fade.height, closeTo(art.height * 0.23, 1));
    expect(tester.getRect(find.byType(KStatusScrim)).height, 48);
  });

  testWidgets('the fade takes the colours of the ground under it', (
    tester,
  ) async {
    const boundary = ValueKey('boundary');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        home: const Center(
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox(
              width: 100,
              height: 100,
              child: CoverTintBackground(
                palette: [Color(0xFFFF0000), Color(0xFF0000FF)],
                base: Color(0xFF00FF00),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 50,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: Color(0xFFFFFFFF)),
                          KGroundFade(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final render = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundary),
      );
      final image = await render.toImage();
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      for (final x in [10, 50, 90]) {
        for (var channel = 0; channel < 3; channel++) {
          int at(int y) => data.getUint8((y * 100 + x) * 4 + channel);
          expect(at(49), closeTo(at(50), 8), reason: 'x $x, $channel');
        }
      }
      image.dispose();
    });
  });

  testWidgets('a fade carried across the ground takes the colours of where it '
      'now stands, when it is told of the move', (tester) async {
    const boundary = ValueKey('boundary');
    final position = ValueNotifier(1.0);
    addTearDown(position.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        home: Center(
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox.square(
              dimension: 100,
              child: CoverTintBackground(
                palette: const [Color(0xFFFF0000), Color(0xFF0000FF)],
                base: const Color(0xFF00FF00),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    height: 50,
                    child: ClipRect(
                      child: ValueListenableBuilder(
                        valueListenable: position,
                        child: RepaintBoundary(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              const ColoredBox(color: Color(0xFFFFFFFF)),
                              KGroundFade(moves: position),
                            ],
                          ),
                        ),
                        builder: (context, at, child) => FractionalTranslation(
                          translation: Offset(at, 0),
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    position.value = 0;
    await tester.pump();
    await tester.runAsync(() async {
      final render = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundary),
      );
      final image = await render.toImage();
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      for (final x in [10, 50, 90]) {
        for (var channel = 0; channel < 3; channel++) {
          int at(int y) => data.getUint8((y * 100 + x) * 4 + channel);
          expect(at(49), closeTo(at(50), 8), reason: 'x $x, $channel');
        }
      }
      image.dispose();
    });
  });

  test('the full bleed is drawn only in a window higher than it is wide', () {
    expect(NowPlayingBleed.drawnIn(const Size(393, 873)), isTrue);
    expect(NowPlayingBleed.drawnIn(const Size(800, 801)), isTrue);
    expect(NowPlayingBleed.drawnIn(const Size(800, 800)), isFalse);
    expect(NowPlayingBleed.drawnIn(const Size(873, 393)), isFalse);
  });

  for (final width in [393.0, 440.0, 600.0, 800.0]) {
    testWidgets('the status bar shade at a window $width wide', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 873);
      tester.view.viewPadding = const FakeViewPadding(top: 24);
      tester.view.padding = const FakeViewPadding(top: 24);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_page());
      final shade = find.byType(KStatusScrim);
      final art = tester.getRect(find.byKey(const ValueKey('art')));
      final rect = tester.getRect(shade);
      expect((art.left, art.width), (0, width));
      expect((rect.left, rect.width, rect.height), (0, width, 48));
      expect(tester.getRect(find.byType(KGroundFade)).width, width);
    });
  }
}
