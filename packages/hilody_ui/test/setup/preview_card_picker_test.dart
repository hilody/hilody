import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/setup/k_seek_style_card_parts.dart'
    show SeekStyleOptionsMark;
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

enum _Style { cover, column }

const _options = [
  KPreviewOption<_Style>(
    value: _Style.cover,
    preview: SizedBox(height: 40),
    title: 'Trên ảnh bìa',
    customisable: false,
  ),
  KPreviewOption<_Style>(
    value: _Style.column,
    preview: SizedBox(height: 40),
    title: 'Cột số',
    customisable: false,
  ),
];

/// Opens the picker from a button; the result lands in [results].
Widget _opener(List<_Style?> results, GlobalKey anchor) => Builder(
  builder: (context) => Align(
    alignment: Alignment.topLeft,
    child: TextButton(
      key: anchor,
      onPressed: () async => results.add(
        await showPreviewCardPicker<_Style>(
          context: context,
          anchor: anchor,
          title: 'Kiểu số thứ tự',
          caption: 'Chọn cách hiện số.',
          options: _options,
          selected: _Style.cover,
        ),
      ),
      child: const Text('Mở'),
    ),
  ),
);

Future<void> _open(
  WidgetTester tester,
  Size size, {
  double textScale = 1,
  bool reduceMotion = false,
}) async {
  useWindow(tester, size);
  final results = <_Style?>[];
  _results = results;
  // The text scale sits above the navigator so the sheet sees it too.
  await tester.pumpWidget(
    MaterialApp(
      theme: buildHilodyTheme(brightness: Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: child!,
      ),
      home: Scaffold(body: _opener(results, GlobalKey())),
    ),
  );
  await tester.tap(find.text('Mở'));
  await tester.pumpAndSettle();
}

List<_Style?> _results = [];

void main() {
  const mobile = Size(400, 800);
  const desktop = Size(1400, 900);

  testWidgets('mobile: a sheet with title, caption and both cards', (
    tester,
  ) async {
    await _open(tester, mobile);
    expect(find.text('Kiểu số thứ tự'), findsOneWidget);
    expect(find.text('Chọn cách hiện số.'), findsOneWidget);
    expect(find.byType(KSeekStyleCard), findsNWidgets(2));
    final a = tester.getRect(find.byType(KSeekStyleCard).first);
    final b = tester.getRect(find.byType(KSeekStyleCard).last);
    final title = tester.getRect(find.text('Kiểu số thứ tự'));
    final caption = tester.getRect(find.text('Chọn cách hiện số.'));
    expect(caption.left, title.left);
    expect(caption.top - title.bottom, 8);
    expect(a.top - caption.bottom, 8);
    expect(b.top, greaterThan(a.bottom), reason: 'one card per row');
    expect(a.width, b.width);
    expect(a.left, b.left);
    // Only the chosen card shows its tick; the other keeps the room, invisible.
    final opacities = [
      for (final o in tester.widgetList<AnimatedOpacity>(
        find.ancestor(
          of: find.byType(KCheckMark),
          matching: find.byType(AnimatedOpacity),
        ),
      ))
        o.opacity,
    ];
    expect(opacities, [1.0, 0.0]);
    expect(find.byType(SeekStyleOptionsMark), findsNothing);
  });

  testWidgets('desktop: cards stacked, panel padding 12 and gap 8', (
    tester,
  ) async {
    await _open(tester, desktop);
    final a = tester.getRect(find.byType(KSeekStyleCard).first);
    final b = tester.getRect(find.byType(KSeekStyleCard).last);
    expect(a.width, kPreviewCardPickerWidth - 24);
    expect(b.top - a.bottom, 8);
    expect(a.left, b.left);
  });

  testWidgets('mobile: the sheet cards fill its content, gap 12', (
    tester,
  ) async {
    await _open(tester, mobile);
    final a = tester.getRect(find.byType(KSeekStyleCard).first);
    final b = tester.getRect(find.byType(KSeekStyleCard).last);
    expect(a.width, mobile.width - 32);
    expect(b.top - a.bottom, 12);
  });

  testWidgets('plain cards have no box behind the picture', (tester) async {
    await _open(tester, mobile);
    // The card is the only filled box around the picture slot.
    final slot = find.descendant(
      of: find.byType(KSeekStyleCard).first,
      matching: find.byType(SizedBox),
    );
    final boxes = find.ancestor(
      of: slot.first,
      matching: find.descendant(
        of: find.byType(KSeekStyleCard).first,
        matching: find.byType(DecoratedBox),
      ),
    );
    expect(boxes, findsOneWidget, reason: 'only the card itself paints');
  });

  testWidgets('Up and Down move focus through the stacked cards', (
    tester,
  ) async {
    await _open(tester, mobile);
    String? focused() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<KSeekStyleCard>()
        ?.title;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    expect(focused(), 'Trên ảnh bìa');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(focused(), 'Cột số');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(focused(), 'Trên ảnh bìa');
    expect(_results, isEmpty);
    expect(find.byType(KSeekStyleCard), findsNWidgets(2));
  });

  testWidgets('a low window scrolls to the second card', (tester) async {
    await _open(tester, const Size(400, 300));
    expect(tester.takeException(), isNull);
    final scroll = find.byType(SingleChildScrollView).first;
    await tester.drag(scroll, const Offset(0, -400));
    await tester.pumpAndSettle();
    final last = tester.getRect(find.byType(KSeekStyleCard).last);
    expect(last.bottom, lessThanOrEqualTo(300));
  });

  testWidgets(
    'in a low window Down shows the whole second card, Up the first',
    (tester) async {
      await _open(tester, const Size(400, 300));
      final cards = find.byType(KSeekStyleCard);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final second = tester.getRect(cards.last);
      expect(second.bottom, lessThanOrEqualTo(300), reason: 'end in view');
      expect(second.top, greaterThanOrEqualTo(0));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      final first = tester.getRect(cards.first);
      expect(first.top, greaterThanOrEqualTo(0), reason: 'start in view');
      expect(first.bottom, lessThanOrEqualTo(300));
    },
  );

  testWidgets('Down then Up at once ends on the first card, in view', (
    tester,
  ) async {
    await _open(tester, const Size(400, 190));
    final cards = find.byType(KSeekStyleCard);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    final focused = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<KSeekStyleCard>();
    expect(focused?.title, 'Trên ảnh bìa');
    final first = tester.getRect(cards.first);
    final view = tester.getRect(find.byType(SingleChildScrollView).first);
    expect(first.top, greaterThanOrEqualTo(view.top), reason: 'start in view');
    expect(first.bottom, lessThanOrEqualTo(view.bottom), reason: 'end in view');
  });

  testWidgets('200 % text in a low window scrolls too', (tester) async {
    await _open(tester, const Size(400, 400), textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byType(KSeekStyleCard).last).bottom,
      lessThanOrEqualTo(400),
    );
  });

  testWidgets('desktop: a 344 wide panel', (tester) async {
    await _open(tester, desktop);
    final body = find.ancestor(
      of: find.byType(KPreviewCardGroup<_Style>),
      matching: find.byType(ConstrainedBox),
    );
    final widths = [
      for (final e in body.evaluate())
        tester.getSize(find.byElementPredicate((x) => x == e)).width,
    ];
    expect(widths, contains(kPreviewCardPickerWidth));
  });

  testWidgets('a tap returns the value and closes', (tester) async {
    await _open(tester, mobile);
    await tester.tap(find.text('Cột số'));
    await tester.pumpAndSettle();
    expect(_results, [_Style.column]);
    expect(find.byType(KSeekStyleCard), findsNothing);
  });

  testWidgets('the chosen card also closes with its value', (tester) async {
    await _open(tester, mobile);
    await tester.tap(find.text('Trên ảnh bìa'));
    await tester.pumpAndSettle();
    expect(_results, [_Style.cover]);
    expect(find.byType(KSeekStyleCard), findsNothing);
  });

  testWidgets('arrow keys only move focus; Enter chooses', (tester) async {
    await _open(tester, desktop);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(_results, isEmpty);
    expect(find.byType(KSeekStyleCard), findsNWidgets(2));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_results, [_Style.column]);
  });

  testWidgets('Esc returns null', (tester) async {
    await _open(tester, desktop);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_results, [null]);
    expect(find.byType(KSeekStyleCard), findsNothing);
  });

  testWidgets('a tap outside returns null', (tester) async {
    await _open(tester, desktop);
    await tester.tapAt(const Offset(1200, 700));
    await tester.pumpAndSettle();
    expect(_results, [null]);
  });

  testWidgets('200 % text stacks the cards in one column', (tester) async {
    await _open(tester, mobile, textScale: 2);
    final a = tester.getRect(find.byType(KSeekStyleCard).first);
    final b = tester.getRect(find.byType(KSeekStyleCard).last);
    expect(b.top, greaterThan(a.bottom - 1));
  });

  testWidgets('animations off: the choice resolves without waiting', (
    tester,
  ) async {
    await _open(tester, mobile, reduceMotion: true);
    await tester.tap(find.text('Cột số'));
    await tester.pumpAndSettle();
    expect(_results, [_Style.column]);
  });
}
