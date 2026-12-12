import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a scaled band is laid out at the full band and drawn smaller', (
    tester,
  ) async {
    Size? laidOut;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 200,
            child: KScaledBand(
              scale: 0.5,
              child: LayoutBuilder(
                builder: (context, box) {
                  laidOut = box.biggest;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(laidOut, const Size(400, seekBandHeight));
    expect(tester.getSize(find.byType(KScaledBand)), const Size(200, 36));
  });

  testWidgets('the scroll page gives the cover what the viewport leaves', (
    tester,
  ) async {
    double? budget;
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          child: SizedBox(
            height: 500,
            child: NowPlayingScrollPage(
              reservedBelow: 300,
              cover: (context, b) {
                budget = b;
                return const SizedBox(height: 100);
              },
              lineHeight: 60,
              line: const SizedBox(),
              below: const SizedBox(height: 50),
              card: const SizedBox(),
            ),
          ),
        ),
      ),
    );
    expect(budget, 500 - 8 - 24 - 300 - 16);
    expect(budget, NowPlayingScrollPage.budgetFor(500, 300));
    expect(NowPlayingCoverBox.sideWithin(360, 100), NowPlayingCoverBox.minSide);
    expect(NowPlayingCoverBox.sideWithin(360, 1000), 296);
    expect(NowPlayingCoverBox.sideWithin(360, 250), 250);
    // Down to a whole dp.
    expect(NowPlayingCoverBox.sideWithin(360, 250.9), 250);
    expect(NowPlayingCoverBox.sideWithin(375.5, 1000), 311);
    // A window narrower than the smallest cover.
    expect(NowPlayingCoverBox.sideWithin(200, 100), 136);
  });

  testWidgets('a scale outside (0, 1] is refused', (tester) async {
    expect(
      () => KScaledBand(scale: 0, child: const SizedBox()),
      throwsAssertionError,
    );
  });
}
