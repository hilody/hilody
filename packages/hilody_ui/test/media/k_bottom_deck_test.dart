import 'dart:math' as math;

import 'package:flutter/rendering.dart'
    show RenderClipRect, RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/nunito.dart';

/// The caller's side of the deck: the shown page and the list of pages.
class _Live {
  final page = ValueNotifier('b');
  final ids = ValueNotifier(const ['a', 'b', 'c']);
  final opened = <String>[];
  final changes = <String>[];
  var parentDrag = 0.0;

  void dispose() {
    page.dispose();
    ids.dispose();
  }
}

const _width = 360.0;

/// A page that draws the one line of a deck page, or [draw] instead.
class _Page extends KDeckPage {
  const _Page({
    required this.id,
    required this.label,
    required this.text,
    this.action,
    this.leading,
    this.draw,
    this.onOpen,
  });

  @override
  final String id;
  @override
  final String label;
  final String text;
  final String? action;
  final Widget? leading;
  final Widget Function(KDeckRoom room)? draw;
  @override
  final VoidCallback? onOpen;

  @override
  String get spoken => action == null ? text : '$text · $action';

  @override
  Widget build(BuildContext context, KDeckRoom room) =>
      draw?.call(room) ??
      KDeckLine(text: text, action: action, leading: leading);
}

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

Future<_Live> _pump(
  WidgetTester tester, {
  double inset = 0,
  double textScale = 1,
  double width = _width,
  bool reduceMotion = false,
  TextDirection direction = TextDirection.ltr,
  String fallback = 'c',
}) async {
  useWindow(tester, Size(width, 640));
  final live = _Live();
  addTearDown(live.dispose);
  await tester.pumpWidget(
    host(
      textScale: textScale,
      reduceMotion: reduceMotion,
      Directionality(
        textDirection: direction,
        child: GestureDetector(
          onVerticalDragUpdate: (d) => live.parentDrag += d.primaryDelta!,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ListenableBuilder(
              listenable: Listenable.merge([live.page, live.ids]),
              builder: (context, _) => KBottomDeck(
                pages: [
                  for (final id in live.ids.value)
                    _Page(
                      id: id,
                      label: 'Label $id',
                      text: 'Text $id',
                      onOpen: () => live.opened.add(id),
                    ),
                ],
                page: live.page.value,
                onChanged: (id) {
                  live.changes.add(id);
                  live.page.value = id;
                },
                fallback: fallback,
                bottomInset: inset,
                previousLabel: 'Previous page',
                nextLabel: 'Next page',
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return live;
}

/// Drags the row by [dx] slowly enough to be no flick.
Future<void> _drag(WidgetTester tester, String on, double dx) async {
  await tester.timedDrag(
    find.text('Text $on'),
    Offset(dx, 0),
    const Duration(seconds: 1),
  );
  await tester.pumpAndSettle();
}

double _left(WidgetTester tester, String id) =>
    tester.getTopLeft(find.text('Text $id')).dx;

void main() {
  testWidgets('a slow drag past 48 changes the page, a shorter one snaps '
      'back', (tester) async {
    final live = await _pump(tester);
    final rest = _left(tester, 'b');
    await _drag(tester, 'b', -40);
    expect(live.changes, isEmpty);
    expect(_left(tester, 'b'), closeTo(rest, 0.01));
    await _drag(tester, 'b', -60);
    expect(live.changes, ['c']);
    await _drag(tester, 'c', 60);
    expect(live.changes, ['c', 'b']);
  });

  testWidgets('a flick shorter than 48 changes the page', (tester) async {
    final live = await _pump(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Text b')),
    );
    for (var i = 1; i <= 4; i++) {
      await finger.moveBy(
        const Offset(-10, 0),
        timeStamp: Duration(milliseconds: 8 * i),
      );
    }
    await finger.up(timeStamp: const Duration(milliseconds: 33));
    await tester.pumpAndSettle();
    expect(live.changes, ['c']);
  });

  testWidgets('the row follows the finger 1:1 and a third of it past an end', (
    tester,
  ) async {
    final live = await _pump(tester);
    final rest = _left(tester, 'b');
    var finger = await tester.startGesture(
      tester.getCenter(find.text('Text b')),
    );
    await finger.moveBy(const Offset(-30, 0));
    await finger.moveBy(const Offset(-70, 0));
    await tester.pump();
    expect(_left(tester, 'b'), closeTo(rest - 100, 0.01));
    await finger.up();
    await tester.pumpAndSettle();

    live.page.value = 'c';
    await tester.pumpAndSettle();
    finger = await tester.startGesture(tester.getCenter(find.text('Text c')));
    await finger.moveBy(const Offset(-90, 0));
    await tester.pump();
    expect(_left(tester, 'c'), closeTo(rest - 30, 0.01));
    await finger.up();
    await tester.pumpAndSettle();

    live.page.value = 'a';
    await tester.pumpAndSettle();
    finger = await tester.startGesture(tester.getCenter(find.text('Text a')));
    await finger.moveBy(const Offset(90, 0));
    await tester.pump();
    expect(_left(tester, 'a'), closeTo(rest + 30, 0.01));
    await finger.up();
  });

  testWidgets('a cancelled drag past 48 returns to the shown page', (
    tester,
  ) async {
    final live = await _pump(tester);
    final rest = _left(tester, 'b');
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Text b')),
    );
    await finger.moveBy(const Offset(-60, 0));
    await finger.moveBy(const Offset(-40, 0));
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(live.changes, isEmpty);
    expect(live.opened, isEmpty);
    expect(_left(tester, 'b'), closeTo(rest, 0.01));
    await _drag(tester, 'b', -60);
    expect(live.changes, ['c']);
  });

  testWidgets('a flick back takes the drag back', (tester) async {
    final live = await _pump(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Text b')),
    );
    await finger.moveBy(const Offset(-120, 0), timeStamp: Duration.zero);
    for (var i = 1; i <= 6; i++) {
      await finger.moveBy(
        const Offset(10, 0),
        timeStamp: Duration(milliseconds: 500 + 7 * i),
      );
    }
    await finger.up(timeStamp: const Duration(milliseconds: 543));
    await tester.pumpAndSettle();
    expect(live.changes, isEmpty);
  });

  testWidgets('a page list that changes under a finger drops the drag', (
    tester,
  ) async {
    final live = await _pump(tester);
    final rest = _left(tester, 'b');
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Text b')),
    );
    await finger.moveBy(const Offset(-100, 0));
    live.ids.value = const ['b', 'c'];
    await tester.pump();
    expect(_left(tester, 'b'), closeTo(rest, 0.01));
    await finger.moveBy(const Offset(-30, 0));
    await tester.pump();
    expect(_left(tester, 'b'), closeTo(rest, 0.01));
    await finger.up();
    await tester.pumpAndSettle();
    expect(live.changes, isEmpty);
  });

  testWidgets('a vertical drag on the row goes to the parent', (tester) async {
    final live = await _pump(tester);
    await tester.drag(find.text('Text b'), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(live.parentDrag, lessThan(-50));
    expect(live.changes, isEmpty);
    expect(live.opened, isEmpty);
  });

  testWidgets('a tap opens the shown page', (tester) async {
    final live = await _pump(tester);
    await tester.tap(find.byType(KPressable));
    await tester.pumpAndSettle();
    expect(live.opened, ['b']);
  });

  testWidgets('one dot per page 8 apart, the shown one 18 x 6, at the end of '
      'the name row', (tester) async {
    await _pump(tester);
    final dots = find.byType(AnimatedContainer);
    expect(dots, findsNWidgets(3));
    expect(tester.getSize(dots.at(1)), const Size(18, 6));
    expect(tester.getSize(dots.at(0)), const Size(6, 6));
    expect(
      tester.getRect(dots.at(1)).left - tester.getRect(dots.at(0)).right,
      8,
    );
    expect(tester.getRect(dots.at(2)).right, _width - 24);
  });

  /// The middle of the half of the dots that is [fromEnd] halves from the end.
  Offset half(WidgetTester tester, int fromEnd, {bool rtl = false}) {
    final deck = tester.getRect(find.byType(KBottomDeck));
    final inwards = 57.0 * fromEnd + 28;
    return Offset(
      rtl ? deck.left + inwards : deck.right - inwards,
      deck.top + 40,
    );
  }

  for (final direction in TextDirection.values) {
    final rtl = direction == TextDirection.rtl;
    testWidgets('the halves of the dots go back and on, ${direction.name}; one '
        'that leads nowhere opens the page', (tester) async {
      final live = await _pump(tester, direction: direction);
      await tester.tapAt(half(tester, 1, rtl: rtl));
      await tester.pumpAndSettle();
      expect(live.changes, ['a']);
      // The first page: nothing before it.
      await tester.tapAt(half(tester, 1, rtl: rtl));
      await tester.pumpAndSettle();
      expect(live.changes, ['a']);
      expect(live.opened, ['a']);
      await tester.tapAt(half(tester, 0, rtl: rtl));
      await tester.pumpAndSettle();
      await tester.tapAt(half(tester, 0, rtl: rtl));
      await tester.pumpAndSettle();
      expect(live.changes, ['a', 'b', 'c']);
      await tester.tapAt(half(tester, 0, rtl: rtl));
      await tester.pumpAndSettle();
      expect(live.changes, ['a', 'b', 'c']);
      expect(live.opened, ['a', 'c']);
    });
  }

  testWidgets('screen reader: one button, the shown page, with the actions '
      'that lead somewhere', (tester) async {
    final handle = tester.ensureSemantics();
    final live = await _pump(tester);
    List<String> actions() => [
      for (final id
          in tester
                  .getSemantics(find.bySemanticsLabel(RegExp('^Label')))
                  .getSemanticsData()
                  .customSemanticsActionIds ??
              const <int>[])
        CustomSemanticsAction.getAction(id)!.label!,
    ];
    expect(find.bySemanticsLabel('Label b, Text b'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Label [ac]|Text [ac]')), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Label b, Text b')),
      isSemantics(isButton: true, hasTapAction: true, isFocusable: true),
    );
    expect(actions(), unorderedEquals(['Previous page', 'Next page']));
    tester.semantics.customAction(
      find.semantics.byLabel('Label b, Text b'),
      const CustomSemanticsAction(label: 'Next page'),
    );
    await tester.pumpAndSettle();
    expect(live.changes, ['c']);
    expect(actions(), ['Previous page']);
    tester.semantics.customAction(
      find.semantics.byLabel('Label c, Text c'),
      const CustomSemanticsAction(label: 'Previous page'),
    );
    await tester.pumpAndSettle();
    expect(live.changes, ['c', 'b']);
    live.page.value = 'a';
    await tester.pumpAndSettle();
    expect(actions(), ['Next page']);
    // The dots and the other pages add nothing a screen reader can press.
    expect(find.semantics.byAction(SemanticsAction.tap), findsOne);
    handle.dispose();
  });

  testWidgets('keyboard: one tab stop, arrows page, Enter opens', (
    tester,
  ) async {
    final live = await _pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final stop = FocusManager.instance.primaryFocus;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(stop));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(live.opened, ['c']);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(live.page.value, 'a');
  });

  for (final (scale, height) in [(1.0, 73.0), (1.6, 73.0), (2.0, 76.0)]) {
    testWidgets('text ×$scale: the compact deck is $height and its line stands '
        'whole above the bar', (tester) async {
      await _pump(tester, textScale: scale, inset: 24);
      final deck = tester.getRect(find.byType(KBottomDeck));
      expect(deck.height, height + 24);
      final line = tester.getRect(find.text('Text b'));
      final name = tester.getRect(find.text('Label b'));
      expect(line.top, greaterThanOrEqualTo(name.bottom));
      expect(line.bottom, lessThanOrEqualTo(deck.bottom - 24));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a long name is cut 76 before the end, clear of the dots', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: _width,
            child: KBottomDeck(
              pages: [
                _Page(
                  id: 'a',
                  label: 'A name far too long for one row of this narrow deck',
                  text: 'S',
                ),
              ],
              page: 'a',
              onChanged: _ignore,
              fallback: 'a',
              bottomInset: 0,
              previousLabel: 'p',
              nextLabel: 'n',
            ),
          ),
        ),
      ),
    );
    final row = find.ancestor(
      of: find.textContaining('A name'),
      matching: find.byType(Row),
    );
    expect(tester.getRect(row.first).left, 24);
    expect(tester.getRect(row.first).right, _width - 76);
  });

  testWidgets('the label is in onSurfaceVariant', (tester) async {
    await _pump(tester);
    final context = tester.element(find.byType(KBottomDeck));
    expect(
      tester.widget<Text>(find.text('Label b')).style!.color,
      Theme.of(context).colorScheme.onSurfaceVariant,
    );
  });

  for (final inset in [0.0, 24.0, 34.0, 48.0]) {
    testWidgets('inset $inset: the page reaches the edge, a tap stops above '
        'the bar', (tester) async {
      final live = await _pump(tester, inset: inset);
      final deck = tester.getRect(find.byType(KBottomDeck));
      final button = tester.getRect(find.byType(KPressable));
      expect(deck.bottom, 640);
      expect(deck.height, 73 + inset);
      expect(button.bottom, 640 - inset);
      expect(button.top, deck.top);
      final page = find.ancestor(
        of: find.text('Text b'),
        matching: find.byType(ClipRect),
      );
      expect(tester.getRect(page.first).bottom, 640);
      if (inset > 0) {
        await tester.tapAt(Offset(100, 640 - inset + 1));
        expect(live.opened, isEmpty);
      }
      await tester.tapAt(Offset(100, 640 - inset - 1));
      expect(live.opened, ['b']);
    });
  }

  testWidgets('a page may paint the accents of its first line a little over '
      'its top, and no further', (tester) async {
    await _pump(tester);
    final clip = find.descendant(
      of: find.byType(KBottomDeck),
      matching: find.byType(ClipRect),
    );
    final size = tester.getSize(clip);
    final box = tester.renderObject<RenderClipRect>(clip);
    expect(
      box.clipper!.getClip(size),
      Rect.fromLTRB(0, -8, size.width, size.height),
    );
  });

  testWidgets('heightOf is what the deck takes', (tester) async {
    for (final (scale, inset) in [(1.0, 34.0), (4.0, 0.0)]) {
      await _pump(tester, textScale: scale, inset: inset);
      final context = tester.element(find.byType(KBottomDeck));
      expect(
        tester.getSize(find.byType(KBottomDeck)).height,
        KBottomDeck.heightOf(
          scaler: MediaQuery.textScalerOf(context),
          bottomInset: inset,
        ),
      );
    }
  });

  testWidgets('half way through a swipe the name stands where it was and the '
      'page has moved', (tester) async {
    await _pump(tester);
    final name = tester.getTopLeft(find.text('Label b'));
    final line = _left(tester, 'b');
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(KPressable)),
    );
    await finger.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(tester.getTopLeft(find.text('Label b')), name);
    expect(_left(tester, 'b'), closeTo(line - 100, 0.01));
    await finger.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('no frame of its own, and the width it is given past 640', (
    tester,
  ) async {
    await _pump(tester, width: 800);
    final button = tester.getRect(find.byType(KPressable));
    expect((button.left, button.right), (0, 800));
    final framed = find.descendant(
      of: find.byType(KBottomDeck),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox && (w.decoration as BoxDecoration).border != null,
      ),
    );
    expect(framed, findsNothing);
  });

  testWidgets('pressed, the deck keeps its size and lights up over the page', (
    tester,
  ) async {
    await _pump(tester);
    final pressable = tester.widget<KPressable>(find.byType(KPressable));
    expect(pressable.shrinks, isFalse);
    // Painted after the page: its ink is what a press shows.
    final stack = tester.widget<Stack>(
      find
          .ancestor(of: find.byType(KPressable), matching: find.byType(Stack))
          .first,
    );
    int at(Type type) => stack.children.indexWhere(
      (child) => find
          .descendant(
            of: find.byWidget(child),
            matching: find.byType(type),
            matchRoot: true,
          )
          .evaluate()
          .isNotEmpty,
    );
    expect(at(KPressable), greaterThan(at(KDeckLine)));
  });

  testWidgets('a page at rest off screen ticks nothing', (tester) async {
    final live = await _pump(tester);
    bool ticks(String id) =>
        TickerMode.valuesOf(tester.element(find.text('Text $id'))).enabled;
    expect((ticks('a'), ticks('b'), ticks('c')), (false, true, false));
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(KPressable)),
    );
    await finger.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect((ticks('a'), ticks('b'), ticks('c')), (false, true, true));
    await finger.up();
    await tester.pumpAndSettle();
    expect(live.page.value, 'c');
    expect((ticks('a'), ticks('b'), ticks('c')), (false, false, true));
  });

  testWidgets('a removed shown page gives way to the fallback, and the caller '
      'hears it', (tester) async {
    // The fallback does not sit where the removed page was.
    final live = await _pump(tester, fallback: 'a');
    live.ids.value = const ['a', 'c'];
    await tester.pumpAndSettle();
    expect(live.changes, ['a']);
    expect(_left(tester, 'a'), lessThan(_width));
    expect(_left(tester, 'a'), greaterThan(0));
  });

  testWidgets('a page added before the shown one does not move it', (
    tester,
  ) async {
    final live = await _pump(tester);
    live.ids.value = const ['b', 'c'];
    await tester.pumpAndSettle();
    final at = _left(tester, 'b');
    live.ids.value = const ['a', 'b', 'c'];
    await tester.pump();
    expect(_left(tester, 'b'), at);
    expect(live.changes, isEmpty);
  });

  testWidgets('right to left: a drag to the right goes on, and so does the '
      'left arrow', (tester) async {
    final live = await _pump(tester, direction: TextDirection.rtl);
    final rest = _left(tester, 'b');
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Text b')),
    );
    await finger.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(_left(tester, 'b'), closeTo(rest + 30, 0.01));
    await finger.cancel();
    await tester.pumpAndSettle();
    await _drag(tester, 'b', 60);
    expect(live.changes, ['c']);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(live.page.value, 'b');
  });

  testWidgets('reduced motion jumps to the new page', (tester) async {
    final live = await _pump(tester, reduceMotion: true);
    final at = _left(tester, 'b');
    live.page.value = 'c';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(_left(tester, 'c'), at);
  });

  testWidgets('the rows take no focus and keep their state by page id', (
    tester,
  ) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    final b = _Page(
      id: 'b',
      label: 'b',
      text: 'b',
      leading: Focus(focusNode: node, child: const _Counter()),
    );
    const a = _Page(id: 'a', label: 'a', text: 'a');
    Future<void> pump(List<KDeckPage> pages) => tester.pumpWidget(
      host(
        KBottomDeck(
          pages: pages,
          page: 'b',
          onChanged: (_) {},
          fallback: 'b',
          bottomInset: 0,
          previousLabel: 'Previous page',
          nextLabel: 'Next page',
        ),
      ),
    );
    await pump([a, b]);
    node.requestFocus();
    await tester.pump();
    expect(node.hasFocus, isFalse);
    final state = tester.state(find.byType(_Counter));
    await pump([b, a]);
    expect(tester.state(find.byType(_Counter)), same(state));
  });

  group('the action of a page, with the real font', () {
    setUpAll(loadBundledNunito);

    // The longest states of the lyrics page, 360 wide inside the page's 24.
    const states = [
      ('Chưa cài nguồn lời trực tuyến', 'Cài'),
      ('Lời không chạy theo bài', 'Xem cả lời'),
      ('Nguồn lời cần cấu hình', 'Mở cài đặt'),
      ('Đã tìm, không thấy lời', 'Tìm thêm'),
      ('Chưa có lời trong máy', 'Tìm trực tuyến'),
      ('No online lyrics source yet', 'Install'),
      ('Lyrics don’t follow the song', 'Show all'),
      ('Lyrics sources need setup', 'Open settings'),
      ('Network error while searching', 'Try again'),
      ('Instrumental song', 'Not instrumental?'),
    ];

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('is whole beside a cut sentence at ×$scale', (tester) async {
        useWindow(tester, const Size(360, 800));
        for (final (text, action) in states) {
          await tester.pumpWidget(
            host(
              textScale: scale,
              Center(
                child: SizedBox(
                  width: 312,
                  child: KBottomDeck(
                    pages: [
                      _Page(
                        id: 'a',
                        label: 'Lời bài hát',
                        text: text,
                        action: action,
                      ),
                    ],
                    page: 'a',
                    onChanged: (_) {},
                    fallback: 'a',
                    bottomInset: 0,
                    previousLabel: 'Previous page',
                    nextLabel: 'Next page',
                  ),
                ),
              ),
            ),
          );
          final deck = tester.getRect(find.byType(KBottomDeck));
          final words = find.text(' · $action');
          final rect = tester.getRect(words);
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: words, matching: find.byType(RichText)),
          );
          expect(
            paragraph.size.width,
            closeTo(paragraph.getMaxIntrinsicWidth(double.infinity), 0.5),
            reason: '$action is cut',
          );
          expect(rect.left, greaterThanOrEqualTo(deck.left), reason: action);
          expect(rect.right, lessThanOrEqualTo(deck.right), reason: action);
          expect(tester.takeException(), isNull, reason: action);
        }
      });
    }

    testWidgets('a screen reader hears both', (tester) async {
      useWindow(tester, const Size(360, 800));
      await tester.pumpWidget(
        host(
          KBottomDeck(
            pages: const [_Page(id: 'a', label: 'L', text: 'S', action: 'Do')],
            page: 'a',
            onChanged: (_) {},
            fallback: 'a',
            bottomInset: 0,
            previousLabel: 'p',
            nextLabel: 'n',
          ),
        ),
      );
      expect(find.bySemanticsLabel('L, S · Do'), findsOneWidget);
    });
  });

  group('the room of a page', () {
    Future<List<KDeckRoom>> pump(
      WidgetTester tester, {
      required double? row,
      double textScale = 1,
    }) async {
      useWindow(tester, const Size(360, 640));
      final rooms = <KDeckRoom>[];
      await tester.pumpWidget(
        host(
          textScale: textScale,
          Align(
            alignment: Alignment.bottomCenter,
            child: KBottomDeck(
              pages: [
                _Page(
                  id: 'a',
                  label: 'L',
                  text: 'S',
                  draw: (room) {
                    rooms.add(room);
                    return const SizedBox.expand();
                  },
                ),
              ],
              page: 'a',
              onChanged: _ignore,
              fallback: 'a',
              row: row,
              bottomInset: 24,
              previousLabel: 'p',
              nextLabel: 'n',
            ),
          ),
        ),
      );
      return rooms;
    }

    for (final (scale, row, under, line) in [
      (1.0, 144.0, 141.0, false),
      (1.0, null, 43.0, true),
      (1.0, 46.0, 43.0, true),
      (2.0, 144.0, 133.0, false),
      (2.0, null, 38.0, true),
    ]) {
      testWidgets('text ×$scale, row $row: $under under the name', (
        tester,
      ) async {
        final room = (await pump(tester, row: row, textScale: scale)).last;
        expect(room.size, Size(360, under + 24));
        expect(room.foot, 24);
        expect(room.line, line);
        final deck = tester.getSize(find.byType(KBottomDeck)).height;
        expect(deck, 27 + (row ?? (scale == 2 ? 49 : 46)) + 24);
      });
    }
  });

  testWidgets('a fade that a swipe carries stays the colour of the ground '
      'under it', (tester) async {
    useWindow(tester, const Size(393, 852));
    const boundary = ValueKey('boundary');
    final page = ValueNotifier('blank');
    addTearDown(page.dispose);
    await tester.pumpWidget(
      host(
        RepaintBoundary(
          key: boundary,
          child: CoverTintBackground(
            palette: const [
              Color(0xFFFF0000),
              Color(0xFF00FF00),
              Color(0xFF0000FF),
              Color(0xFFFFFF00),
            ],
            child: Align(
              alignment: Alignment.bottomCenter,
              // Tight, so the swipe lays out nothing of the ground: what
              // repaints the fade is the swipe itself.
              child: SizedBox(
                height: 27 + 144,
                width: 393,
                child: ValueListenableBuilder(
                  valueListenable: page,
                  builder: (context, shown, _) => KBottomDeck(
                    row: 144,
                    pages: [
                      _Page(
                        id: 'blank',
                        label: 'Label',
                        text: '',
                        draw: (_) => const SizedBox.shrink(),
                      ),
                      _Page(
                        id: 'fade',
                        label: 'Label',
                        text: '',
                        draw: (room) => KGroundFade(moves: room.moves),
                      ),
                    ],
                    page: shown,
                    onChanged: (id) => page.value = id,
                    fallback: 'blank',
                    bottomInset: 0,
                    previousLabel: 'Previous page',
                    nextLabel: 'Next page',
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    /// The pixels under the name row.
    Future<Uint8List> ground() async {
      final deck = tester.getRect(find.byType(KBottomDeck));
      late Uint8List rows;
      await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(boundary))
            .toImage();
        final data = (await image.toByteData())!;
        rows = Uint8List.fromList(
          data.buffer.asUint8List(
            (deck.top.ceil() + 40) * 393 * 4,
            (deck.height.floor() - 41) * 393 * 4,
          ),
        );
        image.dispose();
      });
      return rows;
    }

    final bare = await ground();
    void same(Uint8List now) {
      var far = 0;
      for (var i = 0; i < bare.length; i++) {
        far = math.max(far, (bare[i] - now[i]).abs());
      }
      expect(far, lessThanOrEqualTo(2));
    }

    final finger = await tester.startGesture(
      tester.getCenter(find.byType(KBottomDeck)),
    );
    await finger.moveBy(const Offset(-40, 0));
    // Painted here first: what moves on from it has to paint again.
    await tester.pump();
    await finger.moveBy(const Offset(-160, 0));
    await tester.pump();
    expect(find.byType(KGroundFade), findsOneWidget);
    same(await ground());
    await finger.up();
    await tester.pumpAndSettle();
    expect(page.value, 'fade');
    same(await ground());
  });
}

void _ignore(String _) {}
