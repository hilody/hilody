import 'package:flutter/rendering.dart' show DebugSemanticsDumpOrder;
import 'package:flutter/semantics.dart'
    show SemanticsAction, SemanticsNode, SemanticsOwner;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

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
        cover: (context, budget) => _Card(onInit: onCoverInit ?? () {}),
        // Too high for this window: the card shows.
        lineHeight: 60,
        line: const Text('line'),
        below: ValueListenableBuilder(
          valueListenable: live.time,
          builder: (context, time, _) => Text(time),
        ),
        card: Column(
          children: [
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
      ),
    ),
  );
  return live;
}

const _coverKey = Key('cover');
const _lineKey = Key('line');
const _belowKey = Key('buttons');
const _cardKey = Key('modes card');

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
  double reserved = 359.2,
  double lineHeight = 88,
  List<String>? built,
  ValueNotifier<String>? live,
}) async {
  useWindow(tester, size);
  await tester.pumpWidget(
    host(
      NowPlayingScrollPage(
        reservedBelow: reserved,
        belowFoldTail: 56,
        cover: (context, budget) => _Part(
          'cover',
          built,
          child: NowPlayingCoverBox(
            heightBudget: budget,
            minSideGiveUp: 44,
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
        card: _Part(
          'card',
          built,
          key: _cardKey,
          child: const SizedBox(height: 130, child: Text('card')),
        ),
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
  ('a card grows', (live) => live.cardHeight.value += 40),
  ('a card shrinks', (live) => live.cardHeight.value -= 40),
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

  group('the lyric line or the card', () {
    // The height of the real page from the title to the buttons, text ×1.
    const reserved = 359.2;

    for (final (width, height, line, side) in [
      (412.0, 811.0, true, 348.0),
      (360.0, 696.0, true, 256.0),
      (390.0, 707.0, true, 267.0),
      (393.0, 769.0, true, 329.0),
      (375.0, 591.0, false, 183.0),
      (360.0, 536.0, false, 140.0),
      // A landscape phone and a tablet follow the same rule.
      (844.0, 334.0, false, 140.0),
      (800.0, 1224.0, true, 420.0),
    ]) {
      testWidgets('$width x $height: ${line ? 'line' : 'card'}, cover $side', (
        tester,
      ) async {
        await _pumpModes(tester, Size(width, height), reserved: reserved);
        expect(find.text('line'), line ? findsOneWidget : findsNothing);
        expect(find.text('card'), line ? findsNothing : findsOneWidget);
        expect(tester.getSize(find.byKey(_coverKey)), Size.square(side));
        final below = tester.getRect(find.byKey(_belowKey));
        final cover = tester.getRect(find.byKey(_coverKey));
        expect(cover.top, 8);
        if (line) {
          final box = tester.getRect(find.byKey(_lineKey));
          expect(box.top, cover.bottom + 24);
          expect(box.height, 88);
          expect(below.top, box.bottom + 8);
          expect(
            _position(tester).maxScrollExtent,
            closeTo(
              width == 800
                  ? 0
                  : width == 412
                  ? 40.2
                  : 63.2,
              .001,
            ),
          );
          expect(below.bottom - 56, lessThanOrEqualTo(height - 8));
        } else {
          expect(below.top, cover.bottom + 24);
          expect(
            tester.getRect(find.byKey(_cardKey)).top,
            closeTo(below.bottom + 20, 0.001),
          );
          expect(_position(tester).maxScrollExtent, greaterThan(0));
        }
      });
    }

    // The heights of the real title-to-buttons block and lyric line.
    for (final scale in [1.0, 1.1, 1.15, 1.3, 1.5, 2.0]) {
      final reserved = 280 + 79.2 * scale;
      final line = 88 * scale;
      testWidgets('with the line there is never a hair to scroll, at any '
          'window height, text ×$scale', (tester) async {
        for (final width in [360.0, 393.0]) {
          await _pumpModes(
            tester,
            Size(width, 500),
            reserved: reserved,
            lineHeight: line,
          );
          var lines = 0;
          final cap = NowPlayingCoverBox.sideFor(width);
          final fixed = 40 + line + reserved;
          for (final height in [
            for (var h = 504.0; h <= 944; h += .5) h,
            for (var side = 200.0; side <= 296; side++) fixed + 16 + side,
            for (var delta = -1.0; delta <= 1; delta += .25)
              fixed + cap + 16 + delta,
          ]) {
            tester.view.physicalSize = Size(width, height);
            await tester.pump();
            if (find.text('line').evaluate().isEmpty) {
              expect(height - fixed + 48, lessThan(192));
              continue;
            }
            lines++;
            final cut = tester.getRect(find.byKey(_belowKey)).bottom - height;
            expect(cut, lessThanOrEqualTo(48.000001));
            final extent = _position(tester).maxScrollExtent;
            if (cut < .999999) {
              expect(extent, 0, reason: '$width x $height');
            } else {
              expect(extent, closeTo(cut + 16, .000001));
            }
          }
          expect(lines, greaterThan(100));
        }
      });
    }

    test('the actual width and the visible end limit the line', () {
      double? budget(double width) => NowPlayingScrollPage.lineBudgetFor(
        572,
        300,
        88,
        width: width,
        tail: 56,
      );
      expect(budget(255.9), isNull);
      expect(budget(256), 192);
    });

    testWidgets('a half dp cut keeps the line and the minimum cover', (
      tester,
    ) async {
      // The 256-wide window caps the cover at 192. Only the last half dp
      // of the buttons and the trailing air fall below the fold.
      const height = 8 + 192 + 24 + 88 + 8 + 300 - .5;
      await _pumpModes(tester, const Size(256, height), reserved: 300);
      expect(find.text('line'), findsOneWidget);
      expect(find.text('card'), findsNothing);
      expect(tester.getSize(find.byKey(_coverKey)), const Size.square(192));
      expect(_position(tester).maxScrollExtent, .5);
    });

    test('air absorbs overflow until a whole dp of tiles is cut', () {
      for (final (overflow, side, air) in [
        (-1.0, 348, 16),
        (0.0, 348, 16),
        (8.0, 348, 8),
        (16.0, 348, 0),
        (16.5, 347, .5),
        (17.0, 348, 16),
        (64.0, 348, 16),
      ]) {
        final layout = NowPlayingScrollPage.layoutWithLine(
          412,
          348 + 64 - overflow,
          56,
        );
        expect(layout.side, side);
        expect(layout.bottomAir, air);
      }
    });

    test('the line shows from a cover of 192 on', () {
      const fixed = 8 + 24 + 88 + 8 + 300 + 16;
      double? budget(double cover) =>
          NowPlayingScrollPage.lineBudgetFor(fixed + cover, 300, 88);
      expect(budget(192), 192);
      expect(budget(191.5), isNull);
      expect(NowPlayingCoverBox.lineMinSide, 192);
    });

    testWidgets('a resize across the limit swaps them, one at a time; cover, '
        'buttons and the scroll view stay the same', (tester) async {
      final built = <String>[];
      await _pumpModes(tester, const Size(360, 696), built: built);
      expect(built, ['cover', 'line', 'below']);
      final scroll = tester.state(find.byType(Scrollable));
      tester.view.physicalSize = const Size(360, 536);
      await tester.pump();
      expect(find.text('line'), findsNothing);
      expect(built, ['cover', 'line', 'below', 'card']);
      tester.view.physicalSize = const Size(360, 696);
      await tester.pump();
      expect(find.text('card'), findsNothing);
      expect(built, ['cover', 'line', 'below', 'card', 'line']);
      expect(tester.state(find.byType(Scrollable)), same(scroll));
    });

    testWidgets('a finger that holds the page during the swap: the page ends '
        'up at its top', (tester) async {
      await _pumpModes(tester, const Size(360, 536));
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

    testWidgets('scrolling to the tiles survives a line change', (
      tester,
    ) async {
      final text = ValueNotifier('one');
      addTearDown(text.dispose);
      await _pumpModes(tester, const Size(360, 696), live: text);
      await tester.dragFrom(
        tester.getCenter(find.byKey(_coverKey)),
        const Offset(0, -120),
      );
      await tester.pumpAndSettle();
      final offset = _position(tester).pixels;
      expect(offset, greaterThan(0));
      text.value = 'another line';
      await tester.pump();
      expect(_position(tester).pixels, offset);
    }, variant: _mobile);

    testWidgets('the line is a layout and a paint boundary of its own', (
      tester,
    ) async {
      await _pumpModes(tester, const Size(360, 696));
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
      _viewportHeight - NowPlayingScrollPage.air,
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

  testWidgets('a card far below the fold comes into view when asked to', (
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

    testWidgets('a card far below the fold is hidden, focusable, and scrolls '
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
              cover: (_, budget) =>
                  SizedBox.square(dimension: budget.clamp(0, 200)),
              line: const SizedBox.expand(),
              lineHeight: 88,
              below: const SizedBox(height: 200),
              card: const SizedBox(height: 120),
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
