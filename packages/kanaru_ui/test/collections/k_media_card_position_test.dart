import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Widget _row({int? position = 3, bool current = false, Widget? leading}) =>
    Align(
      alignment: Alignment.topCenter,
      child: KMediaCard(
        title: 'Blinding Lights',
        line2: 'The Weeknd',
        position: position,
        leading: leading,
        current: current,
        style: KMediaCardStyle.flat,
        trailing: const Icon(KIcons.moreVert),
      ),
    );

void main() {
  testWidgets('the number sits in a 40 dp column, 8 dp before the text', (
    tester,
  ) async {
    await tester.pumpWidget(host(_row()));
    final number = tester.getRect(find.text('3'));
    final title = tester.getRect(find.text('Blinding Lights'));
    final row = tester.getRect(find.byType(KMediaCard));
    // 8 dp row padding, then the 40 dp column, then the 8 dp gap.
    final columnStart = row.left + KMediaCard.sidePadding;
    expect(number.center.dx, closeTo(columnStart + 20, 0.5));
    expect(title.left, closeTo(columnStart + 40 + 8, 0.5));
  });

  testWidgets('the row is as tall as its text, with no cover room', (
    tester,
  ) async {
    await tester.pumpWidget(host(_row()));
    final numbered = tester.getSize(find.byType(KMediaCard)).height;
    await tester.pumpWidget(
      host(_row(position: null, leading: const SizedBox.square(dimension: 56))),
    );
    final covered = tester.getSize(find.byType(KMediaCard)).height;
    expect(numbered, lessThan(covered));
    expect(covered, greaterThanOrEqualTo(KMediaCard.coverSize));
  });

  testWidgets('the equalizer replaces the number while current', (
    tester,
  ) async {
    await tester.pumpWidget(host(_row(current: true)));
    expect(find.text('3'), findsNothing);
    expect(find.byType(KEqualizerIcon), findsOneWidget);
    await tester.pumpWidget(host(_row()));
    expect(find.text('3'), findsOneWidget);
    expect(find.byType(KEqualizerIcon), findsNothing);
  });

  testWidgets('screen readers hear the number before the title', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_row()));
    final label = tester.getSemantics(find.text('Blinding Lights')).label;
    expect(label, contains('Blinding Lights'));
    expect(label, startsWith('3.'));
    expect(label.indexOf('3.'), lessThan(label.indexOf('Blinding Lights')));
    handle.dispose();
  });

  testWidgets('the current row is still read as its number', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_row(current: true)));
    final label = tester.getSemantics(find.text('Blinding Lights')).label;
    expect(label, startsWith('3.'));
    handle.dispose();
  });

  testWidgets('the number uses tabular figures', (tester) async {
    await tester.pumpWidget(host(_row()));
    final style = tester.widget<Text>(find.text('3')).style;
    expect(style?.fontFeatures, contains(const FontFeature.tabularFigures()));
  });

  testWidgets('loading with a number shows the number, no cover block', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topCenter,
          child: KMediaCard(
            title: 'Blinding Lights',
            position: 3,
            loading: true,
            style: KMediaCardStyle.flat,
          ),
        ),
      ),
    );
    final plain = tester.getSize(find.byType(KMediaCard)).height;
    expect(find.byType(KCover), findsNothing);
    await tester.pumpWidget(host(_row(position: 3)));
    expect(plain, tester.getSize(find.byType(KMediaCard)).height);
  });

  testWidgets('a number and a cover cannot be given together', (tester) async {
    expect(
      () =>
          KMediaCard(title: 't', position: 1, leading: const SizedBox.shrink()),
      throwsAssertionError,
    );
  });

  testWidgets('150 % text does not overflow', (tester) async {
    await tester.pumpWidget(host(_row(position: 12), textScale: 1.5));
    expect(tester.takeException(), isNull);
  });
}
