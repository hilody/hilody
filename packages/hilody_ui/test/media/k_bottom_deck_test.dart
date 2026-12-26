import 'package:flutter/rendering.dart' show RenderParagraph;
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

/// A page that draws the line of a deck page, or [draw] instead.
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
  final Widget Function(Widget line, KDeckRoom room)? draw;
  @override
  final VoidCallback? onOpen;

  @override
  String get spoken => action == null ? text : '$text · $action';

  @override
  Widget build(BuildContext context, KDeckRoom room) {
    final line = KDeckLine(
      label: label,
      text: text,
      action: action,
      icon: KIcons.info,
      leading: leading,
    );
    return draw == null ? line : draw!(line, room);
  }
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
    await tester.tap(find.text('Text b'));
    await tester.pumpAndSettle();
    expect(live.opened, ['b']);
  });

  testWidgets('one 20 wide dot per page, the shown one 16 x 6, a tap goes '
      'there', (tester) async {
    final live = await _pump(tester);
    final dots = find.byType(AnimatedContainer);
    expect(dots, findsNWidgets(3));
    expect(tester.getSize(dots.at(1)), const Size(16, 6));
    expect(tester.getSize(dots.at(0)), const Size(6, 6));
    expect(
      tester.getCenter(dots.at(1)).dx - tester.getCenter(dots.at(0)).dx,
      20,
    );
    await tester.tapAt(tester.getCenter(dots.at(0)) + const Offset(0, 9));
    await tester.pumpAndSettle();
    expect(live.changes, ['a']);
  });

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

  for (final scale in [1.0, 2.0]) {
    testWidgets('text ${scale}x keeps the row 46', (tester) async {
      await _pump(tester, textScale: scale);
      expect(tester.getSize(find.byType(KPressable)).height, 46);
      expect(tester.getSize(find.byType(KBottomDeck)).height, 73);
      expect(find.text('Text b'), findsOneWidget);
    });
  }

  testWidgets('large text drops the label from the row, not from the '
      'semantics', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    expect(find.text('Label b'), findsOneWidget);
    await _pump(tester, textScale: 2);
    expect(find.text('Label b'), findsNothing);
    expect(find.bySemanticsLabel('Label b, Text b'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('both lines at 1.3, the text alone at 1.48', (tester) async {
    await _pump(tester, textScale: 1.3);
    expect(find.text('Label b'), findsOneWidget);
    await _pump(tester, textScale: 1.48);
    expect(find.text('Label b'), findsNothing);
    expect(find.text('Text b'), findsOneWidget);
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
    testWidgets(
      'inset $inset: the body reaches the edge, the row stays above',
      (tester) async {
        await _pump(tester, inset: inset);
        final deck = tester.getRect(find.byType(KBottomDeck));
        final row = tester.getRect(find.byType(KPressable));
        expect(deck.bottom, 640);
        expect(deck.height, 73 + inset);
        expect(row.bottom, 640 - inset);
        expect(row.height, 46);
        // The card's body is painted under the inset, down to the edge.
        final body = tester.getRect(
          find
              .byWidgetPredicate(
                (w) =>
                    w is DecoratedBox &&
                    (w.decoration as BoxDecoration).borderRadius ==
                        KRadius.floating,
              )
              .last,
        );
        expect(body.bottom, greaterThanOrEqualTo(640));
      },
    );
  }

  testWidgets('heightOf is what the deck takes', (tester) async {
    for (final (scale, inset) in [(1.0, 34.0), (4.0, 0.0)]) {
      await _pump(tester, textScale: scale, inset: inset);
      final context = tester.element(find.byType(KBottomDeck));
      expect(
        tester.getSize(find.byType(KBottomDeck)).height,
        KBottomDeck.heightOf(
          scaler: MediaQuery.textScalerOf(context),
          text: Theme.of(context).textTheme,
          bottomInset: inset,
        ),
      );
    }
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

  testWidgets('on a wide page the card is 640, centred', (tester) async {
    await _pump(tester, width: 900);
    final row = tester.getRect(find.byType(KPressable));
    expect(row.width, 640);
    expect(row.center.dx, 450);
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

  group('a tall row', () {
    Future<void> pump(
      WidgetTester tester, {
      required double? row,
      bool tall = true,
      double textScale = 1,
    }) async {
      useWindow(tester, const Size(360, 640));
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
                  draw: (line, room) => !tall || room.line
                      ? line
                      : KDeckTall(
                          first: line,
                          rows: const [KDeckRow(text: 'more')],
                        ),
                ),
              ],
              page: 'a',
              onChanged: (_) {},
              fallback: 'a',
              row: row,
              bottomInset: 24,
              previousLabel: 'p',
              nextLabel: 'n',
            ),
          ),
        ),
      );
    }

    testWidgets('paints the row it is given and draws the whole page', (
      tester,
    ) async {
      await pump(tester, row: 144);
      expect(tester.getSize(find.byType(KBottomDeck)).height, 27 + 144 + 24);
      expect(find.text('more'), findsOneWidget);
      expect(tester.getSize(find.byType(KDeckRow)).height, 32);
      expect(find.byType(ShaderMask), findsOneWidget);
      // One button for the whole page.
      expect(find.bySemanticsLabel('L, S'), findsOneWidget);
    });

    testWidgets('the card has no lower corners', (tester) async {
      await pump(tester, row: 144);
      final radius = tester.widget<KPressable>(find.byType(KPressable)).radius;
      expect(radius!.bottomLeft, Radius.zero);
      expect(radius.bottomRight, Radius.zero);
      expect(radius.topLeft, isNot(Radius.zero));
    });

    testWidgets('the compact row stays as it is', (tester) async {
      await pump(tester, row: 46);
      expect(tester.getSize(find.byType(KBottomDeck)).height, 27 + 46 + 24);
      expect(find.text('more'), findsNothing);
    });

    testWidgets('rows grow with the text', (tester) async {
      await pump(tester, row: 176, textScale: 2);
      expect(tester.getSize(find.byType(KDeckRow)).height, 64);
      expect(tester.takeException(), isNull);
    });
  });
}
