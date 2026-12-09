import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The pill's label in the bundled Nunito at 100 % text: every value the sleep
/// timer reserves for the end of the queue shows whole, and the clock values
/// and the words ("Bài", "Track", "Album") keep the width they had.
void main() {
  setUpAll(() async {
    final loader = FontLoader('Nunito');
    for (final f in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('assets/fonts/Nunito-$f.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  });

  Future<(double box, double natural)> measure(
    WidgetTester tester,
    String label,
    List<String> reserved,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildKanaruTheme(brightness: Brightness.light),
        home: Center(
          child: KPill(
            icon: KIcons.sleepTimerActive,
            label: label,
            reservedLabels: reserved,
            onPressed: () {},
          ),
        ),
      ),
    );
    final texts = find.descendant(
      of: find.byType(KPill),
      matching: find.byType(Text),
    );
    final shown = tester.widget<Text>(texts.last);
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: Theme.of(tester.element(texts.last)).textTheme.labelMedium!
            .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    expect(shown.data, label);
    return (tester.getSize(texts.last).width, painter.width);
  }

  for (final label in [
    'Cuối hàng',
    'Queue end',
    '1234 bài',
    '1234 tracks',
    '999 tracks',
    'Bài',
    'Track',
    'Album',
    '00:00:00',
  ]) {
    testWidgets('"$label" is not cut', (tester) async {
      final (box, natural) = await measure(tester, label, [label]);
      expect(box, greaterThanOrEqualTo(natural - 0.01), reason: label);
    });
  }

  testWidgets('a value that fitted before keeps its width', (tester) async {
    for (final label in ['Bài', 'Track', 'Album', '0:00:00']) {
      final (box, natural) = await measure(tester, label, [label]);
      expect(box, closeTo(natural, 0.5), reason: label);
    }
  });
}
