import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

Widget _title({VoidCallback? onSeeAll, String text = 'Albums'}) => Align(
  alignment: Alignment.topCenter,
  child: KSeeAllTitle(
    text: text,
    onSeeAll: onSeeAll,
    seeAllTooltip: 'See all',
    seeAllLabel: 'See all: $text',
  ),
);

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('a long title stays on one line ($name)', (tester) async {
      useWindow(tester, const Size(300, 600));
      await tester.pumpWidget(
        host(
          _title(onSeeAll: () {}, text: 'A very long section title ' * 6),
          brightness: brightness,
          textScale: scale,
        ),
      );
      expect(byIconButton('See all'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('title is a header, the button is labelled', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_title(onSeeAll: () {})));
    expect(
      tester.getSemantics(find.text('Albums')),
      isSemantics(label: 'Albums', isHeader: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('See all: Albums')),
      isSemantics(label: 'See all: Albums', isButton: true),
    );
    handle.dispose();
  });

  testWidgets('Tab focuses the button and Enter opens', (tester) async {
    var opened = 0;
    await tester.pumpWidget(host(_title(onSeeAll: () => opened++)));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(opened, 1);
  });

  testWidgets('tapping the title opens too; no onSeeAll = plain title', (
    tester,
  ) async {
    var opened = 0;
    await tester.pumpWidget(host(_title(onSeeAll: () => opened++)));
    await tester.tap(find.text('Albums'));
    expect(opened, 1);
    await tester.pumpWidget(host(_title()));
    expect(find.byType(KIconButton), findsNothing);
  });
}
