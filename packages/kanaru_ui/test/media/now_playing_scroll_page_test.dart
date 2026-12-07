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
      ),
    ),
  );
  return live;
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
}
