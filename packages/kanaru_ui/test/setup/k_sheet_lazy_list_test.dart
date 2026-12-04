import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

Widget _host({
  required Size size,
  double textScale = 1,
  EdgeInsets insets = EdgeInsets.zero,
  double? parentHeight,
  required int count,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: MediaQueryData(
      size: size,
      viewInsets: insets,
      textScaler: TextScaler.linear(textScale),
    ),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        height: parentHeight,
        child: SingleChildScrollView(
          child: KSheetLazyList(
            itemCount: count,
            itemBuilder: (_, i) => SizedBox(height: 80, child: Text('row $i')),
          ),
        ),
      ),
    ),
  ),
);

double _listHeight(WidgetTester tester) =>
    tester.getSize(find.byType(ListView)).height;

void main() {
  testWidgets('small window at 200 % text: the list fits the window and '
      'builds only nearby rows', (tester) async {
    await tester.pumpWidget(
      _host(size: const Size(400, 300), textScale: 2, count: 1000),
    );
    expect(_listHeight(tester), closeTo(300 * 0.6, 0.01));
    expect(tester.takeException(), isNull);
    expect(find.text('row 999'), findsNothing);
    expect(find.text('row 0'), findsOneWidget);
  });

  testWidgets('the keyboard inset lowers the room', (tester) async {
    await tester.pumpWidget(
      _host(
        size: const Size(400, 600),
        insets: const EdgeInsets.only(bottom: 300),
        count: 10,
      ),
    );
    expect(_listHeight(tester), closeTo(300 * 0.6, 0.01));
  });

  testWidgets('a bounded parent lowers the room', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(400, 800)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              height: 200,
              // Loose inside the 200 dp box, as in a sheet with a max height.
              child: Align(
                alignment: Alignment.topLeft,
                child: KSheetLazyList(
                  itemCount: 10,
                  itemBuilder: (_, i) => Text('row $i'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(_listHeight(tester), closeTo(200 * 0.6, 0.01));
  });
}
