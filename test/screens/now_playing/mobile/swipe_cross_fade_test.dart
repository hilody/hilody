import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swipe.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/swipe_cross_fade.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the ground stays and fades to the neighbour by the distance', (
    tester,
  ) async {
    final swipe = CoverSwipe(vsync: const TestVSync());
    addTearDown(swipe.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SwipeCrossFade(
          swipe: swipe,
          current: const SizedBox(key: ValueKey('current')),
          previous: const SizedBox(key: ValueKey('previous')),
          next: const SizedBox(key: ValueKey('next')),
        ),
      ),
    );
    expect(find.byType(Opacity), findsNothing);
    // Both neighbours are built before any swipe.
    Element ground(String key) =>
        tester.element(find.byKey(ValueKey(key), skipOffstage: false));
    final built = [ground('previous'), ground('next')];
    final at = tester.getRect(find.byKey(const ValueKey('current')));

    swipe
      ..start(side: 400, step: 400)
      ..update(-100, hasPrevious: true, hasNext: true);
    await tester.pump();
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0.25);
    expect(find.byKey(const ValueKey('next')), findsOneWidget);
    expect(find.byKey(const ValueKey('previous')), findsNothing);
    expect(tester.getRect(find.byKey(const ValueKey('current'))), at);

    swipe.update(200, hasPrevious: true, hasNext: true);
    await tester.pump();
    expect(find.byKey(const ValueKey('previous')), findsOneWidget);
    expect(find.byKey(const ValueKey('next')), findsNothing);
    // And they are the same ones all along.
    expect([ground('previous'), ground('next')], built);
  });
}
