import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('counted hiding requires matching show calls and clamps at 0', () {
    final source = FlightSource();
    addTearDown(source.dispose);

    expect(source.hidden.value, isFalse);
    source.show();
    expect(source.hidden.value, isFalse);

    source.hide();
    source.hide();
    expect(source.hidden.value, isTrue);

    source.show();
    expect(source.hidden.value, isTrue);

    source.show();
    expect(source.hidden.value, isFalse);

    source.show();
    expect(source.hidden.value, isFalse);
  });

  testWidgets('visibleRectOf clips to the nearest scrollable viewport', (
    tester,
  ) async {
    final source = FlightSource();
    final controller = ScrollController();
    addTearDown(() {
      source.dispose();
      controller.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            height: 200,
            child: ListView(
              controller: controller,
              children: [
                FlightPieceHost(
                  source: source,
                  piece: FlightPiece.cover,
                  child: const SizedBox(width: 200, height: 100),
                ),
                const SizedBox(height: 600),
              ],
            ),
          ),
        ),
      ),
    );

    expect(
      source.visibleRectOf(FlightPiece.cover),
      const Rect.fromLTWH(0, 0, 200, 100),
    );

    controller.jumpTo(40);
    await tester.pump();
    expect(
      source.visibleRectOf(FlightPiece.cover),
      const Rect.fromLTWH(0, 0, 200, 60),
    );

    controller.jumpTo(150);
    await tester.pump();
    expect(source.visibleRectOf(FlightPiece.cover), Rect.zero);
  });
}
