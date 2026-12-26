import 'package:flutter/rendering.dart' show DebugSemanticsDumpOrder;
import 'package:flutter/semantics.dart'
    show SemanticsAction, SemanticsNode, SemanticsOwner;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

/// Cover side and lyric line or card under a 24 status bar, for the bottom
/// insets 0, 24, 34 and 48.
const _insets = [0.0, 24.0, 34.0, 48.0];
const _table = [
  (
    Size(360, 640),
    1,
    [(223.0, false), (199.0, false), (189.0, false), (175.0, false)],
  ),
  (
    Size(360, 640),
    2,
    [(160.0, false), (140.0, false), (140.0, false), (140.0, false)],
  ),
  (
    Size(360, 800),
    1,
    [(287.0, true), (263.0, true), (253.0, true), (239.0, true)],
  ),
  (
    Size(360, 800),
    2,
    [(296.0, false), (296.0, false), (286.0, false), (272.0, false)],
  ),
  (
    Size(393, 873),
    1,
    [(329.0, true), (329.0, true), (326.0, true), (312.0, true)],
  ),
  (
    Size(393, 873),
    2,
    [(209.0, true), (329.0, false), (329.0, false), (329.0, false)],
  ),
  (
    Size(412, 915),
    1,
    [(348.0, true), (348.0, true), (348.0, true), (348.0, true)],
  ),
  (
    Size(412, 915),
    2,
    [(251.0, true), (227.0, true), (217.0, true), (203.0, true)],
  ),
  (
    Size(800, 1280),
    1,
    [(420.0, true), (420.0, true), (420.0, true), (420.0, true)],
  ),
  (
    Size(800, 1280),
    2,
    [(420.0, true), (420.0, true), (420.0, true), (420.0, true)],
  ),
  (
    Size(640, 360),
    1,
    [(140.0, false), (140.0, false), (140.0, false), (140.0, false)],
  ),
  (
    Size(640, 360),
    2,
    [(140.0, false), (140.0, false), (140.0, false), (140.0, false)],
  ),
  (
    Size(800, 360),
    1,
    [(140.0, false), (140.0, false), (140.0, false), (140.0, false)],
  ),
  (
    Size(800, 360),
    2,
    [(140.0, false), (140.0, false), (140.0, false), (140.0, false)],
  ),
];

/// The taller card under a 24 status bar, for the bottom insets 0, 24, 34
/// and 48: the kind chosen and drawn, the cover, the gap over it, the row.
const _c = NowPlayingLyricsKind.card;
const _u = NowPlayingLyricsKind.under;
const _t = NowPlayingLyricsKind.title;
const _v = NowPlayingLyricsKind.cover;
const _tall = [
  (
    _c,
    Size(360, 640),
    [(_c, 223, 8, 46), (_c, 199, 8, 46), (_c, 189, 8, 46), (_c, 175, 8, 46)],
  ),
  (
    _c,
    Size(360, 800),
    [
      (_c, 269, 24, 144),
      (_c, 256, 16, 141),
      (_c, 256, 16, 131),
      (_c, 256, 16, 117),
    ],
  ),
  (
    _c,
    Size(393, 873),
    [
      (_c, 329, 37, 144),
      (_c, 318, 24, 144),
      (_c, 308, 24, 144),
      (_c, 294, 24, 144),
    ],
  ),
  (
    _c,
    Size(412, 915),
    [
      (_c, 348, 40, 164),
      (_c, 348, 36, 144),
      (_c, 348, 26, 144),
      (_c, 336, 24, 144),
    ],
  ),
  (
    _c,
    Size(800, 1280),
    [
      (_c, 420, 40, 176),
      (_c, 420, 40, 176),
      (_c, 420, 40, 176),
      (_c, 420, 40, 176),
    ],
  ),
  (
    _u,
    Size(360, 640),
    [(_c, 223, 8, 46), (_c, 199, 8, 46), (_c, 189, 8, 46), (_c, 175, 8, 46)],
  ),
  (
    _u,
    Size(360, 800),
    [(_u, 287, 8, 46), (_u, 263, 8, 46), (_u, 253, 8, 46), (_u, 239, 8, 46)],
  ),
  (
    _u,
    Size(393, 873),
    [(_u, 308, 24, 82), (_u, 289, 19, 82), (_u, 326, 8, 46), (_u, 312, 8, 46)],
  ),
  (
    _u,
    Size(412, 915),
    [
      (_u, 348, 26, 82),
      (_u, 326, 24, 82),
      (_u, 316, 24, 82),
      (_u, 308, 18, 82),
    ],
  ),
  (
    _u,
    Size(800, 1280),
    [
      (_u, 420, 40, 176),
      (_u, 420, 40, 176),
      (_u, 420, 40, 176),
      (_u, 420, 40, 176),
    ],
  ),
  (
    _t,
    Size(360, 640),
    [(_c, 223, 8, 46), (_c, 199, 8, 46), (_c, 189, 8, 46), (_c, 175, 8, 46)],
  ),
  (
    _t,
    Size(360, 800),
    [(_t, 267, 24, 82), (_t, 295, 8, 46), (_t, 285, 8, 46), (_t, 271, 8, 46)],
  ),
  (
    _t,
    Size(393, 873),
    [
      (_t, 329, 35, 82),
      (_t, 316, 24, 82),
      (_t, 306, 24, 82),
      (_t, 292, 24, 82),
    ],
  ),
  (
    _t,
    Size(412, 915),
    [
      (_t, 348, 40, 100),
      (_t, 348, 34, 82),
      (_t, 348, 24, 82),
      (_t, 334, 24, 82),
    ],
  ),
  (
    _t,
    Size(800, 1280),
    [
      (_t, 420, 40, 176),
      (_t, 420, 40, 176),
      (_t, 420, 40, 176),
      (_t, 420, 40, 176),
    ],
  ),
  (
    _v,
    Size(360, 640),
    [(_v, 223, 8, 46), (_v, 199, 8, 46), (_c, 189, 8, 46), (_c, 175, 8, 46)],
  ),
  (
    _v,
    Size(360, 800),
    [
      (_v, 269, 24, 144),
      (_v, 256, 16, 141),
      (_v, 256, 16, 131),
      (_v, 256, 16, 117),
    ],
  ),
  (
    _v,
    Size(393, 873),
    [
      (_v, 329, 37, 144),
      (_v, 318, 24, 144),
      (_v, 308, 24, 144),
      (_v, 294, 24, 144),
    ],
  ),
  (
    _v,
    Size(412, 915),
    [
      (_v, 348, 40, 164),
      (_v, 348, 36, 144),
      (_v, 348, 26, 144),
      (_v, 336, 24, 144),
    ],
  ),
  (
    _v,
    Size(800, 1280),
    [
      (_v, 420, 40, 176),
      (_v, 420, 40, 176),
      (_v, 420, 40, 176),
      (_v, 420, 40, 176),
    ],
  ),
];

const _viewportHeight = 500.0;
const _ios = TargetPlatformVariant({TargetPlatform.iOS});
const _mobile = TargetPlatformVariant({
  TargetPlatform.iOS,
  TargetPlatform.android,
});

/// What the page shows; changing a value lays the page out again.
class _Live {
  /// A text as wide and as high for every value used here.
  final time = ValueNotifier('0:38');

  /// Height of the card in the middle of the page.
  final cardHeight = ValueNotifier<double>(300);

  void dispose() {
    time.dispose();
    cardHeight.dispose();
  }
}

/// A card that counts how often its state is made.
class _Card extends StatefulWidget {
  const _Card({required this.onInit});

  final VoidCallback onInit;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) =>
      const SizedBox(width: 200, height: 100, child: Text('cover'));
}

Future<_Live> _pump(
  WidgetTester tester, {
  double cardHeight = 300,
  double lastHeight = 300,
  FocusNode? lastFocus,
  VoidCallback? onCoverInit,
}) async {
  useWindow(tester, const Size(360, _viewportHeight));
  final live = _Live()..cardHeight.value = cardHeight;
  addTearDown(live.dispose);
  await tester.pumpWidget(
    host(
      NowPlayingScrollPage(
        reservedBelow: 200,
        cover: (context, budget, _) => _Card(onInit: onCoverInit ?? () {}),
        // Too high for this window: the line does not show.
        lineHeight: 100,
        line: const Text('line'),
        below: Column(
          children: [
            ValueListenableBuilder(
              valueListenable: live.time,
              builder: (context, time, _) => Text(time),
            ),
            ValueListenableBuilder(
              valueListenable: live.cardHeight,
              builder: (context, height, _) => SizedBox(
                key: const Key('card'),
                height: height,
                child: const Text('lyrics'),
              ),
            ),
            SizedBox(
              key: const Key('last'),
              height: lastHeight,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Focus(focusNode: lastFocus, child: const Text('info')),
              ),
            ),
          ],
        ),
        deck: (context, drawn, row) => const SizedBox.shrink(),
        deckHeight: 0,
      ),
    ),
  );
  return live;
}

const _coverKey = Key('cover');
const _lineKey = Key('line');
const _belowKey = Key('buttons');
const _deckKey = Key('deck');

/// The blocks of the real page at 100 % text.
const _below = 288.0;
const _deck = 73.0;

/// A box that notes when its state is made.
class _Part extends StatefulWidget {
  const _Part(this.name, this.built, {super.key, this.child});

  final String name;
  final List<String>? built;
  final Widget? child;

  @override
  State<_Part> createState() => _PartState();
}

class _PartState extends State<_Part> {
  @override
  void initState() {
    super.initState();
    widget.built?.add(widget.name);
  }

  @override
  Widget build(BuildContext context) => widget.child ?? Text(widget.name);
}

/// The page with a real cover box and blocks of fixed height. [live] is the
/// text of the line.
Future<void> _pumpModes(
  WidgetTester tester,
  Size size, {
  double reserved = _below,
  double lineHeight = 88,
  List<String>? built,
  ValueNotifier<String>? live,
}) async {
  useWindow(tester, size);
  await tester.pumpWidget(
    host(
      NowPlayingScrollPage(
        reservedBelow: reserved,
        cover: (context, budget, _) => _Part(
          'cover',
          built,
          child: NowPlayingCoverBox(
            heightBudget: budget,
            builder: (context, side) => const SizedBox.expand(key: _coverKey),
          ),
        ),
        lineHeight: lineHeight,
        line: _Part(
          'line',
          built,
          key: _lineKey,
          child: live == null
              ? null
              : ValueListenableBuilder(
                  valueListenable: live,
                  builder: (context, text, _) => Text(text),
                ),
        ),
        below: _Part(
          'below',
          built,
          child: SizedBox(
            key: _belowKey,
            height: reserved,
            width: double.infinity,
          ),
        ),
        deck: (context, drawn, row) => _Part(
          'deck',
          built,
          key: GlobalObjectKey(tester),
          child: SizedBox(
            key: _deckKey,
            height: _deck,
            width: double.infinity,
            child: Text(drawn.name),
          ),
        ),
        deckHeight: _deck,
      ),
    ),
  );
}

ScrollPosition _position(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable)).position;

/// Where the page is drawn: the top of its first text.
double _drawn(WidgetTester tester) => tester.getTopLeft(find.text('cover')).dy;

/// Puts a finger down and drags by [dy] in steps, without letting go.
Future<TestGesture> _hold(WidgetTester tester, double dy) async {
  final g = await tester.startGesture(const Offset(180, _viewportHeight / 2));
  for (var i = 0; i < 6; i++) {
    await g.moveBy(Offset(0, dy / 6));
    await tester.pump(const Duration(milliseconds: 16));
  }
  return g;
}

final _relayouts = <(String, void Function(_Live))>[
  ('a text of the same size changes', (live) => live.time.value = '0:39'),
  ('a block grows', (live) => live.cardHeight.value += 40),
  ('a block shrinks', (live) => live.cardHeight.value -= 40),
];

void main() {
  group('pulled past an edge on iOS', () {
    for (final (what, relayout) in _relayouts) {
      testWidgets('held past the top: $what, the page stays put', (
        tester,
      ) async {
        final live = await _pump(tester);
        final g = await _hold(tester, 150);
        final pixels = _position(tester).pixels;
        final drawn = _drawn(tester);
        expect(pixels, lessThan(-20));

        relayout(live);
        await tester.pump();
        expect(_position(tester).pixels, pixels);
        expect(_drawn(tester), drawn);

        // The finger goes on from there.
        await g.moveBy(const Offset(0, 10));
        await tester.pump();
        expect(_position(tester).pixels, lessThan(pixels));
        await g.up();
        await tester.pumpAndSettle();
        expect(_position(tester).pixels, 0);
      }, variant: _ios);

      testWidgets('held past the bottom: $what, the page stays put', (
        tester,
      ) async {
        final live = await _pump(tester);
        _position(tester).jumpTo(_position(tester).maxScrollExtent);
        await tester.pump();
        final g = await _hold(tester, -150);
        final position = _position(tester);
        final before = position.pixels;
        final over = before - position.maxScrollExtent;
        final end = tester.getBottomLeft(find.byKey(const Key('last'))).dy;
        final drawn = _drawn(tester);
        final max = position.maxScrollExtent;
        expect(over, greaterThan(20));

        relayout(live);
        await tester.pump();
        if (position.maxScrollExtent < max) {
          // Content went away above the finger: the end of the page stays
          // where it was drawn.
          expect(position.pixels - position.maxScrollExtent, over);
          expect(tester.getBottomLeft(find.byKey(const Key('last'))).dy, end);
        } else {
          expect(position.pixels, before);
          expect(_drawn(tester), drawn);
        }
        await g.up();
        await tester.pumpAndSettle();
        expect(position.outOfRange, isFalse);
      }, variant: _ios);

      for (final (edge, dy) in [('top', 200.0), ('bottom', -200.0)]) {
        testWidgets('bouncing back from the $edge: $what, no jump', (
          tester,
        ) async {
          final live = await _pump(tester);
          final position = _position(tester);
          if (dy < 0) {
            position.jumpTo(position.maxScrollExtent);
            await tester.pump();
          }
          // Out of range by this much, whichever edge.
          double over() => dy > 0
              ? position.minScrollExtent - position.pixels
              : position.pixels - position.maxScrollExtent;
          final g = await _hold(tester, dy);
          // Still for a moment, so the release has no speed of its own.
          await tester.pump(const Duration(milliseconds: 200));
          await g.up();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 48));
          final pixels = position.pixels;
          final drawn = _drawn(tester);
          expect(over(), greaterThan(20));

          relayout(live);
          // No time passes: only the layout can move the page.
          await tester.pump();
          expect(position.pixels, pixels);
          expect(_drawn(tester), drawn);

          // The bounce goes on smoothly to the edge.
          var last = position.pixels;
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            expect((position.pixels - last).abs(), lessThan(20));
            last = position.pixels;
          }
          await tester.pumpAndSettle();
          expect(position.outOfRange, isFalse);
        }, variant: _ios);
      }
    }
  });

  testWidgets('Android stops at both edges, laid out again or not', (
    tester,
  ) async {
    final live = await _pump(tester);
    final position = _position(tester);
    var g = await _hold(tester, 150);
    expect(position.pixels, 0);
    live.time.value = '0:39';
    await tester.pump();
    expect(position.pixels, 0);
    await g.up();
    await tester.pumpAndSettle();

    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    g = await _hold(tester, -150);
    expect(position.pixels, position.maxScrollExtent);
    // A shorter page ends at its new end.
    live.cardHeight.value -= 40;
    await tester.pump();
    expect(position.pixels, position.maxScrollExtent);
    await g.up();
    await tester.pumpAndSettle();
    expect(position.pixels, position.maxScrollExtent);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('a page that fits does not take a drag', (tester) async {
    await _pump(tester, cardHeight: 40, lastHeight: 40);
    final drawn = _drawn(tester);
    expect(_position(tester).maxScrollExtent, 0);
    final g = await _hold(tester, 150);
    expect(_position(tester).pixels, 0);
    expect(_drawn(tester), drawn);
    await g.up();
    await tester.pumpAndSettle();
  }, variant: _mobile);

  group('where the lyrics go', () {
    for (final (chosen, size, cells) in _tall) {
      test('tall card, ${chosen.name} at ${size.width} x ${size.height}', () {
        for (var i = 0; i < _insets.length; i++) {
          final got = nowPlayingLayout(
            width: size.width,
            height: size.height - 24,
            bottomInset: _insets[i],
            screenHeight: size.height,
            below: 288,
            line: 88,
            titleLine: 56,
            deck: 73,
            cardRow: (want: 144, min: 96),
            blockRow: (want: 82, min: 78),
            chosen: chosen,
          );
          expect(
            (got.lyrics, got.side, got.gap, got.row),
            cells[i],
            reason: 'bottom inset ${_insets[i]}',
          );
        }
      });
    }

    test('a row may take the room over a square cover down to tallGap', () {
      ({double gap, double side, double row}) laid(double tallGap) {
        final layout = nowPlayingLayout(
          width: 360,
          height: 696,
          bottomInset: 0,
          screenHeight: 720,
          below: 288,
          line: 88,
          titleLine: 56,
          deck: 76,
          cardRow: (want: 92, min: 89),
          tallGap: tallGap,
          chosen: NowPlayingLyricsKind.card,
        );
        return (gap: layout.gap, side: layout.side, row: layout.row);
      }

      // 373 for the gap, the cover (296, giving up to 40) and the row.
      expect(laid(16).row, 49);
      expect(laid(8), (gap: 9.0, side: 256.0, row: 92.0));
    });

    testWidgets('the tall row heights follow the text size', (tester) async {
      await tester.pumpWidget(host(const SizedBox()));
      final text = Theme.of(tester.element(find.byType(SizedBox))).textTheme;
      TallRow rows(double scale, {required bool lyrics}) =>
          KBottomDeck.tallRowHeights(
            scaler: TextScaler.linear(scale),
            text: text,
            lyrics: lyrics,
          );
      expect(rows(1, lyrics: true), (want: 144.0, min: 96.0));
      expect(rows(1, lyrics: false), (want: 82.0, min: 78.0));
      // Large text: one large row of words and one of translation.
      for (final lyrics in [true, false]) {
        expect(rows(1.6, lyrics: lyrics), (want: 70.0, min: 67.0));
        expect(rows(2, lyrics: lyrics), (want: 92.0, min: 89.0));
      }
    });

    for (final (size, scale, cells) in _table) {
      test('${size.width} x ${size.height}, text ×$scale', () {
        for (var i = 0; i < _insets.length; i++) {
          final layout = nowPlayingLayout(
            width: size.width,
            height: size.height - 24,
            bottomInset: _insets[i],
            screenHeight: size.height,
            // Title, gap, seek, time, controls, sound bar.
            below: scale == 1 ? 288 : 350.4,
            line: scale == 1 ? 88 : 176,
            titleLine: scale == 1 ? 56 : 112,
            deck: 73,
          );
          expect(
            (layout.side, layout.lyrics == NowPlayingLyricsKind.under),
            cells[i],
            reason: 'bottom inset ${_insets[i]}',
          );
          expect(layout.deckPinned, size.height >= 480);
        }
      });
    }

    testWidgets('the line shows from a cover of 192 on', (tester) async {
      const fixed = 8 + 24 + 88 + 8 + _below + _deck;
      await _pumpModes(tester, const Size(360, fixed + 192));
      expect(find.text('line'), findsOneWidget);
      expect(tester.getSize(find.byKey(_coverKey)), const Size.square(192));
      tester.view.physicalSize = const Size(360, fixed + 191.5);
      await tester.pump();
      expect(find.text('line'), findsNothing);
      // The deck is told to take the lyrics.
      expect(find.text('card'), findsOneWidget);
    });

    testWidgets('a chosen card gets no line however large the window', (
      tester,
    ) async {
      final layout = nowPlayingLayout(
        width: 412,
        height: 891,
        bottomInset: 0,
        screenHeight: 915,
        below: 200,
        line: 88,
        titleLine: 56,
        deck: 73,
        chosen: NowPlayingLyricsKind.card,
      );
      expect(layout.lyrics, NowPlayingLyricsKind.card);
      // 891 - 8 - 24 - 200 - 73 = 586, capped at the width's 348.
      expect(layout.side, 348);
    });

    // rest = height - 8 - 24 - 200 - 73; under needs rest - 88 - 8 >= 192,
    // and at 200 % rest - 176 - 8 >= 192.
    // Below the limit the card gets the line's room back, up to the width's
    // 348.
    for (final (name, line, height, cardSide) in [
      ('100 %', 88.0, 593.0, 287.0),
      ('200 %', 176.0, 681.0, 348.0),
    ]) {
      test('under at its limit, text $name', () {
        NowPlayingLayout at(double h) => nowPlayingLayout(
          width: 412,
          height: h,
          bottomInset: 0,
          screenHeight: 915,
          below: 200,
          line: line,
          titleLine: 56,
          deck: 73,
        );
        expect(at(height).lyrics, NowPlayingLyricsKind.under);
        expect(at(height).side, 192);
        expect(at(height - 1).lyrics, NowPlayingLyricsKind.card);
        expect(at(height - 1).side, cardSide);
      });
    }

    // rest = height - 8 - 24 - 200 - 73; title needs rest - 56 - 8 >= 200,
    // and at 200 % rest - 112 - 8 >= 200.
    for (final (name, block, height, cardSide) in [
      ('100 %', 56.0, 569.0, 263.0),
      ('200 %', 112.0, 625.0, 319.0),
    ]) {
      test('under the title at its limit, text $name', () {
        NowPlayingLayout at(double h) => nowPlayingLayout(
          width: 412,
          height: h,
          bottomInset: 0,
          screenHeight: 915,
          below: 200,
          line: 88,
          titleLine: block,
          deck: 73,
          chosen: NowPlayingLyricsKind.title,
        );
        expect(at(height).lyrics, NowPlayingLyricsKind.title);
        expect(at(height).side, 200);
        expect(at(height - 1).lyrics, NowPlayingLyricsKind.card);
        expect(at(height - 1).side, cardSide);
      });
    }

    testWidgets('the deck is pinned at the bottom: blocks in order, nothing '
        'to scroll', (tester) async {
      await _pumpModes(tester, const Size(360, 800));
      final cover = tester.getRect(find.byKey(_coverKey));
      // 23 of the room over the cover is left to the gap.
      expect(cover.top, 23);
      expect(cover.size, const Size.square(296));
      final line = tester.getRect(find.byKey(_lineKey));
      expect(line.top, cover.bottom + 24);
      expect(line.height, 88);
      expect(tester.getRect(find.byKey(_belowKey)).top, line.bottom + 8);
      expect(tester.getRect(find.byKey(_deckKey)).bottom, 800);
      expect(_position(tester).maxScrollExtent, 0);
    });

    testWidgets('a low screen scrolls the deck as the last block of the page', (
      tester,
    ) async {
      await _pumpModes(tester, const Size(640, 360));
      expect(tester.getSize(find.byKey(_coverKey)), const Size.square(140));
      expect(tester.getRect(find.byKey(_deckKey)).top, greaterThan(360));
      expect(
        tester.getRect(find.byKey(_deckKey)).top,
        tester.getRect(find.byKey(_belowKey)).bottom,
      );
      _position(tester).jumpTo(_position(tester).maxScrollExtent);
      await tester.pump();
      expect(tester.getRect(find.byKey(_deckKey)).bottom, 360);
    });

    testWidgets('a resize across the limits swaps line and card and moves the '
        'deck; every block keeps its state', (tester) async {
      final built = <String>[];
      await _pumpModes(tester, const Size(360, 800), built: built);
      expect(built, unorderedEquals(['cover', 'line', 'below', 'deck']));
      final scroll = tester.state(find.byType(Scrollable));
      built.clear();
      tester.view.physicalSize = const Size(360, 470);
      await tester.pump();
      expect(find.text('line'), findsNothing);
      expect(find.text('card'), findsOneWidget);
      expect(built, isEmpty);
      tester.view.physicalSize = const Size(360, 800);
      await tester.pump();
      expect(find.text('card'), findsNothing);
      expect(built, ['line']);
      expect(tester.state(find.byType(Scrollable)), same(scroll));
    });

    testWidgets('a finger that holds the page during the swap: the page ends '
        'up at its top', (tester) async {
      await _pumpModes(tester, const Size(360, 560));
      _position(tester).jumpTo(30);
      await tester.pump();
      final g = await tester.startGesture(const Offset(180, 300));
      for (var i = 0; i < 4; i++) {
        await g.moveBy(const Offset(0, -20));
        await tester.pump();
      }
      expect(_position(tester).pixels, greaterThan(0));
      tester.view.physicalSize = const Size(360, 840);
      await tester.pump();
      await g.moveBy(const Offset(0, -20));
      await g.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_position(tester).pixels, 0);
      expect(find.text('line'), findsOneWidget);
    }, variant: _mobile);

    testWidgets(
      'a fitting page with the line takes no drag, also while the line '
      'changes',
      (tester) async {
        final text = ValueNotifier('one');
        addTearDown(text.dispose);
        await _pumpModes(tester, const Size(360, 840), live: text);
        final below = tester.getRect(find.byKey(_belowKey));
        for (final dy in [150.0, -150.0]) {
          final g = await _hold(tester, dy);
          expect(_position(tester).pixels, 0);
          text.value = 'a much longer line $dy';
          await tester.pump();
          expect(_position(tester).pixels, 0);
          expect(tester.getRect(find.byKey(_belowKey)), below);
          await g.up();
          await tester.pumpAndSettle();
          expect(_position(tester).pixels, 0);
        }
      },
      variant: _mobile,
    );

    testWidgets('the line is a layout and a paint boundary of its own', (
      tester,
    ) async {
      await _pumpModes(tester, const Size(360, 800));
      final box = tester.renderObject<RenderBox>(
        find
            .ancestor(
              of: find.byKey(_lineKey),
              matching: find.byType(RepaintBoundary),
            )
            .first,
      );
      expect(box.constraints, BoxConstraints.tight(const Size(360, 88)));
      expect(box.isRepaintBoundary, isTrue);
    });
  });

  testWidgets('a drag reaches the end of the page', (tester) async {
    await _pump(tester);
    await tester.drag(find.text('cover'), const Offset(0, -2000));
    await tester.pumpAndSettle();
    final position = _position(tester);
    expect(position.pixels, position.maxScrollExtent);
    expect(
      tester.getBottomLeft(find.byKey(const Key('last'))).dy,
      _viewportHeight,
    );
  }, variant: _mobile);

  testWidgets('the cover keeps its state while scrolled away', (tester) async {
    var inits = 0;
    await _pump(tester, lastHeight: 3000, onCoverInit: () => inits++);
    final state = tester.state(find.byType(_Card));
    _position(tester).jumpTo(_position(tester).maxScrollExtent);
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(_Card)), same(state));
    _position(tester).jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(_Card)), same(state));
    expect(inits, 1);
  });

  testWidgets('the page scrolls with the primary controller', (tester) async {
    await _pump(tester);
    final primary = PrimaryScrollController.of(
      tester.element(find.byType(NowPlayingScrollPage)),
    );
    expect(primary.position, same(_position(tester)));
  }, variant: _mobile);

  testWidgets('a block far below the fold comes into view when asked to', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await _pump(tester, lastHeight: 2000, lastFocus: focus);
    expect(
      tester.getTopLeft(find.text('info')).dy,
      greaterThan(_viewportHeight),
    );
    await Scrollable.ensureVisible(tester.element(find.text('info')));
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.text('info')).dy,
      lessThanOrEqualTo(_viewportHeight),
    );

    // Focus traversal does the same.
    _position(tester).jumpTo(0);
    await tester.pump();
    FocusManager.instance.primaryFocus?.nextFocus();
    await tester.pumpAndSettle();
    expect(focus.hasPrimaryFocus, isTrue);
    expect(
      tester.getBottomLeft(find.text('info')).dy,
      lessThanOrEqualTo(_viewportHeight),
    );
  });

  group('screen reader', () {
    SemanticsOwner owner(WidgetTester tester) =>
        tester.binding.renderViews.first.owner!.semanticsOwner!;

    /// Every node in reading order, off screen ones too.
    List<SemanticsNode> nodes(WidgetTester tester) {
      final found = <SemanticsNode>[];
      void visit(SemanticsNode node) {
        found.add(node);
        node
            .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
            .forEach(visit);
      }

      visit(owner(tester).rootSemanticsNode!);
      return found;
    }

    List<String> labels(WidgetTester tester) => [
      for (final node in nodes(tester))
        if (node.label.isNotEmpty) node.label,
    ];

    testWidgets('reads the whole page in order, at the top and at the end', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, lastHeight: 1000);
      const all = ['cover', '0:38', 'lyrics', 'info'];
      expect(labels(tester), all);
      _position(tester).jumpTo(_position(tester).maxScrollExtent);
      await tester.pumpAndSettle();
      expect(labels(tester), all);
      semantics.dispose();
    }, variant: _mobile);

    testWidgets('a block far below the fold is hidden, focusable, and scrolls '
        'into view when the reader goes to it', (tester) async {
      final semantics = tester.ensureSemantics();
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await _pump(tester, lastHeight: 1000, lastFocus: focus);
      SemanticsNode card() =>
          nodes(tester).singleWhere((node) => node.label == 'info');
      expect(card(), isSemantics(isHidden: true, isFocusable: true));
      owner(tester).performAction(card().id, SemanticsAction.showOnScreen);
      await tester.pumpAndSettle();
      expect(card(), isSemantics(isHidden: false, isFocusable: true));
      expect(
        tester.getBottomLeft(find.text('info')).dy,
        lessThanOrEqualTo(_viewportHeight),
      );
      semantics.dispose();
    }, variant: _mobile);

    testWidgets('scrolls the page', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      final scrolling = nodes(tester).singleWhere(
        (node) => node.getSemanticsData().hasAction(SemanticsAction.scrollUp),
      );
      owner(tester).performAction(scrolling.id, SemanticsAction.scrollUp);
      await tester.pumpAndSettle();
      expect(_position(tester).pixels, greaterThan(0));
      semantics.dispose();
    }, variant: _mobile);
  });

  testWidgets('with a KPullScope a fitting page accepts a drag', (
    tester,
  ) async {
    final controller = KPullScrollController();
    addTearDown(controller.dispose);
    var starts = 0;
    await tester.pumpWidget(
      host(
        SizedBox(
          width: 390,
          height: 900,
          child: KPullScope(
            onStart: () {
              starts++;
              return KPullDrag.dead;
            },
            child: NowPlayingScrollPage(
              controller: controller,
              reservedBelow: 200,
              cover: (_, budget, _) =>
                  SizedBox.square(dimension: budget.clamp(0, 200)),
              line: const SizedBox.expand(),
              lineHeight: 88,
              below: const SizedBox(height: 200),
              deck: (context, drawn, row) => const SizedBox.shrink(),
              deckHeight: 0,
            ),
          ),
        ),
      ),
    );
    expect(controller.position.maxScrollExtent, 0);
    final g = await tester.startGesture(const Offset(195, 300));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(0, 15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump();
    expect(starts, 1);
  }, variant: _mobile);
}
