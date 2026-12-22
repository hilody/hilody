import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/finders.dart';
import 'support/host.dart';

const _phone = Size(400, 800);
const _desktop = Size(1400, 900);

List<KSuggestion<int>> _items(int n, {Set<int> disabled = const {}}) => [
  for (var i = 0; i < n; i++)
    KSuggestion(
      value: i,
      title: 'row $i',
      subtitle: 'about $i',
      icon: KIcons.skill,
      enabled: !disabled.contains(i),
    ),
];

Widget _list({
  List<KSuggestion<int>>? items,
  int? selected,
  void Function(int)? onChoose,
  VoidCallback? onFooter,
  String? emptyText,
  double? height,
}) => Align(
  alignment: Alignment.topLeft,
  child: ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: 380,
      maxHeight: height ?? double.infinity,
    ),
    child: KSuggestionList<int>(
      semanticLabel: 'Pick',
      title: 'Skills',
      keyHint: 'Esc closes',
      items: items ?? _items(12),
      selected: selected,
      emptyText: emptyText,
      onChoose: onChoose ?? (_) {},
      footerAction: KSuggestionAction(
        label: 'Manage',
        icon: KIcons.settings,
        onTap: onFooter ?? () {},
      ),
    ),
  ),
);

Rect _scrollRect(WidgetTester tester) =>
    tester.getRect(find.byType(SingleChildScrollView));

/// The whole row [i] is inside the scrolling box.
void _expectInView(WidgetTester tester, int i) {
  final box = _scrollRect(tester);
  final row = tester.getRect(find.text('row $i'));
  expect(row.top, greaterThanOrEqualTo(box.top));
  expect(row.bottom, lessThanOrEqualTo(box.bottom));
}

void main() {
  for (final (name, size, height) in [
    ('phone', _phone, 4.5 * 48),
    ('desktop', _desktop, 6.5 * 40),
  ]) {
    testWidgets('the rows are capped on $name', (tester) async {
      useWindow(tester, size);
      await tester.pumpWidget(host(_list()));
      expect(_scrollRect(tester).height, height);
    });
  }

  testWidgets('moving to row 9 of 12 scrolls it whole into view and back', (
    tester,
  ) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_list(selected: 0)));
    await tester.pumpWidget(host(_list(selected: 9)));
    await tester.pumpAndSettle();
    _expectInView(tester, 9);
    await tester.pumpWidget(host(_list(selected: 0)));
    await tester.pumpAndSettle();
    _expectInView(tester, 0);
  });

  testWidgets('a list that opens far down starts at the selected row', (
    tester,
  ) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_list(selected: 11)));
    await tester.pump();
    _expectInView(tester, 11);
  });

  testWidgets('the scroll to the selected row is animated', (tester) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_list(selected: 0)));
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(find.text('row 9')).dy;
    await tester.pumpWidget(host(_list(selected: 9)));
    await tester.pump();
    expect(tester.getTopLeft(find.text('row 9')).dy, before);
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump(const Duration(milliseconds: 10));
    final midway = tester.getTopLeft(find.text('row 9')).dy;
    await tester.pumpAndSettle();
    expect(midway, greaterThan(tester.getTopLeft(find.text('row 9')).dy));
    _expectInView(tester, 9);
  });

  testWidgets('a shorter box scrolls the selected row back into view', (
    tester,
  ) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_list(selected: 5)));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(_list(selected: 5, height: 180)));
    await tester.pumpAndSettle();
    _expectInView(tester, 5);
  });

  testWidgets('a scroll by hand is left alone by a later layout', (
    tester,
  ) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_list(selected: 0)));
    await tester.pumpAndSettle();
    await tester.drag(find.text('row 3'), const Offset(0, -120));
    await tester.pumpAndSettle();
    final scrolled = tester.getTopLeft(find.text('row 6')).dy;
    // The same height and rows, laid out again.
    await tester.pumpWidget(
      host(
        _list(
          selected: 0,
          items: [
            for (var i = 0; i < 12; i++)
              KSuggestion(
                value: i,
                title: 'row $i',
                subtitle: 'changed $i',
                icon: KIcons.skill,
              ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('row 6')).dy, scrolled);
  });

  testWidgets('with animations off the scroll jumps', (tester) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_list(selected: 0), reduceMotion: true));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(_list(selected: 9), reduceMotion: true));
    await tester.pump();
    _expectInView(tester, 9);
  });

  testWidgets('a tap chooses; a dimmed row cannot be chosen', (tester) async {
    final handle = tester.ensureSemantics();
    final chosen = <int>[];
    await tester.pumpWidget(
      host(
        _list(
          items: _items(3, disabled: {1}),
          onChoose: chosen.add,
        ),
      ),
    );
    await tester.tap(find.text('row 1'));
    await tester.tap(find.text('row 2'));
    expect(chosen, [2]);
    expect(
      tester.getSemantics(find.bySemanticsLabel('row 1, about 1')),
      isSemantics(isButton: true, isEnabled: false, hasTapAction: false),
    );
    handle.dispose();
  });

  testWidgets('the selected row says so; the list is named', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_list(selected: 1)));
    expect(find.bySemanticsLabel('Pick'), findsOneWidget);
    expect(bySemanticsSelected('row 1, about 1'), findsOne);
    expect(bySemanticsSelected('row 0, about 0'), findsNothing);
    handle.dispose();
  });

  testWidgets('the empty row is not a button; the footer still works', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var footer = 0;
    await tester.pumpWidget(
      host(
        _list(items: const [], emptyText: 'Nothing', onFooter: () => footer++),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Nothing')),
      isSemantics(isButton: false, hasTapAction: false),
    );
    await tester.tap(find.text('Manage'));
    expect(footer, 1);
    handle.dispose();
  });

  testWidgets('less height shrinks the rows, then drops the footer, then the '
      'title', (tester) async {
    useWindow(tester, _phone);
    await tester.pumpWidget(host(_list(height: 200)));
    expect(_scrollRect(tester).height, lessThan(4.5 * 48));
    expect(_scrollRect(tester).height, greaterThanOrEqualTo(48));
    expect(find.text('Manage').hitTestable(), findsOneWidget);
    expect(find.text('Skills').hitTestable(), findsOneWidget);

    await tester.pumpWidget(host(_list(height: 110)));
    expect(find.text('Manage').hitTestable(), findsNothing);
    expect(find.text('Skills').hitTestable(), findsOneWidget);
    expect(_scrollRect(tester).height, greaterThanOrEqualTo(48));

    await tester.pumpWidget(host(_list(height: 70)));
    expect(find.text('Skills').hitTestable(), findsNothing);
    expect(_scrollRect(tester).height, 70 - 2 * KSpace.x2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the key hint is for the desktop shell only', (tester) async {
    useWindow(tester, _phone);
    await tester.pumpWidget(host(_list()));
    expect(find.text('Esc closes'), findsNothing);
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_list()));
    expect(find.text('Esc closes'), findsOneWidget);
  });

  testWidgets('the tint is inset on desktop, full width on the phone', (
    tester,
  ) async {
    Rect tint() => tester.getRect(
      find
          .ancestor(of: find.text('row 0'), matching: find.byType(Material))
          .first,
    );
    for (final (size, inset) in [(_phone, 0.0), (_desktop, KSpace.x2)]) {
      useWindow(tester, size);
      await tester.pumpWidget(host(_list(selected: 0)));
      final panel = tester.getRect(find.byType(KSuggestionList<int>));
      expect(tint().left - panel.left, inset);
      expect(panel.right - tint().right, inset);
    }
  });

  for (final (name, size) in [('phone', _phone), ('desktop', _desktop)]) {
    testWidgets('no overflow at 200 % text on $name', (tester) async {
      useWindow(tester, size);
      await tester.pumpWidget(host(_list(selected: 3), textScale: 2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      _expectInView(tester, 3);
    });
  }
}
