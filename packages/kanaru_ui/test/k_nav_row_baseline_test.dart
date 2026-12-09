import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

Widget _row({
  double width = 340,
  double scale = 1,
  String label = 'Hẹn giờ ngủ',
  String? value = '898 bài',
  TextDirection dir = TextDirection.ltr,
}) => host(
  Directionality(
    textDirection: dir,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: KNavRow(
          icon: Icons.timer_outlined,
          selectedIcon: Icons.timer,
          label: label,
          value: value,
          selected: false,
          onTap: () {},
        ),
      ),
    ),
  ),
  textScale: scale,
);

/// Global y of the alphabetic baseline of the paragraph showing [text].
double _baseline(WidgetTester t, String text) {
  final box = t.renderObject<RenderBox>(find.text(text));
  final p = t.renderObject<RenderParagraph>(
    find.descendant(of: find.text(text), matching: find.byType(RichText)),
  );
  return box.localToGlobal(Offset.zero).dy +
      p.computeDistanceToActualBaseline(TextBaseline.alphabetic);
}

void main() {
  testWidgets('one line: label and value share the alphabetic baseline', (
    t,
  ) async {
    await t.pumpWidget(_row());
    final label = t.getRect(find.text('Hẹn giờ ngủ'));
    final value = t.getRect(find.text('898 bài'));
    expect(value.top, lessThan(label.bottom - 0.5), reason: 'one line');
    expect(
      _baseline(t, '898 bài'),
      moreOrLessEquals(_baseline(t, 'Hẹn giờ ngủ'), epsilon: 0.1),
    );
    expect(t.getSize(find.byType(KNavRow)).height, 48);
  });

  testWidgets('one line, RTL: baseline shared, label at start (right)', (
    t,
  ) async {
    await t.pumpWidget(_row(dir: TextDirection.rtl));
    expect(
      _baseline(t, '898 bài'),
      moreOrLessEquals(_baseline(t, 'Hẹn giờ ngủ'), epsilon: 0.1),
    );
    expect(
      t.getRect(find.text('Hẹn giờ ngủ')).left,
      greaterThan(t.getRect(find.text('898 bài')).left),
    );
  });

  testWidgets('stacked at narrow width: value under label, same left', (
    t,
  ) async {
    await t.pumpWidget(_row(width: 216));
    final label = t.getRect(find.text('Hẹn giờ ngủ'));
    final value = t.getRect(find.text('898 bài'));
    expect(value.top, greaterThanOrEqualTo(label.bottom - 0.5));
    expect(value.left, moreOrLessEquals(label.left));
    expect(t.getSize(find.byType(KNavRow)).height, 52);
  });

  testWidgets('stacked at 200 % text: value under label', (t) async {
    await t.pumpWidget(_row(scale: 2));
    final label = t.getRect(find.text('Hẹn giờ ngủ'));
    final value = t.getRect(find.text('898 bài'));
    expect(value.top, greaterThanOrEqualTo(label.bottom - 0.5));
    expect(value.left, moreOrLessEquals(label.left));
    expect(t.getSize(find.byType(KNavRow)).height, 128);
  });
}
