import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/media/k_strip_layout.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

KStripPlan _plan(double width, {double controls = 248, double times = 40}) =>
    KStripPlan.compute(
      width: width,
      leading: 48,
      controls: controls,
      elapsed: times,
      total: times,
      desiredSeek: splitSeekWidth(width),
    );

void main() {
  group('plan', () {
    test('wide body: the group is centred and the text has the rest', () {
      final p = _plan(1920);
      expect(p.seekWidth, 552);
      expect(p.groupLeft, (1920 - (552 + 80 + 16)) / 2);
      expect(p.showsText, isTrue);
    });

    test('the title is cut first: the group stays centred', () {
      final p = _plan(1300);
      expect(p.groupLeft, (1300 - (p.seekWidth + 96)) / 2);
      expect(p.showsText, isTrue);
      // It gets what the left of the group leaves after the cover.
      expect(p.textWidth, p.groupLeft - 12 - 84);
    });

    test('then the title goes, then the group leaves the centre', () {
      final p = _plan(780);
      final centred = (780 - (p.seekWidth + 96)) / 2;
      expect(p.showsText, isFalse);
      expect(p.groupLeft, lessThan(centred));
      // The bar keeps its length; the controls end where the group stops.
      expect(p.seekWidth, splitSeekWidth(780));
      expect(p.groupLeft + p.seekWidth + 96, 780 - 24 - 248 - 12);
    });

    test('only then the bar shortens, never under 160', () {
      final p = _plan(700, controls: 400);
      expect(p.seekWidth, lessThan(splitSeekWidth(700)));
      expect(p.seekWidth, greaterThanOrEqualTo(160));
      final tiny = _plan(500, controls: 400);
      expect(tiny.seekWidth, 160);
    });
  });

  group('widget', () {
    Future<void> pumpStrip(
      WidgetTester tester, {
      required double width,
      double textScale = 1,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 400);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.bottomCenter,
            child: KNowPlayingStrip(
              leading: const SizedBox(key: Key('cover'), width: 48, height: 48),
              text: const Text('A long title that is cut', key: Key('text')),
              elapsed: const Text('0:00', key: Key('elapsed')),
              seek: const SizedBox(key: Key('seek')),
              total: const Text('3:45', key: Key('total')),
              controls: Row(
                key: const Key('controls'),
                mainAxisSize: MainAxisSize.min,
                children: List.generate(
                  5,
                  (i) => const SizedBox(width: 48, height: 48),
                ),
              ),
            ),
          ),
          textScale: textScale,
        ),
      );
    }

    testWidgets('at 1920 the bar is the shared length and text shows', (
      tester,
    ) async {
      await pumpStrip(tester, width: 1920);
      expect(tester.getSize(find.byKey(const Key('seek'))).width, 552);
      expect(find.byKey(const Key('text')).hitTestable(), findsOneWidget);
      expect(tester.getSize(find.byType(KNowPlayingStrip)).height, 72);
    });

    testWidgets('at 780 the text is dropped: not hit, not in semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpStrip(tester, width: 780);
      expect(find.byKey(const Key('text')).hitTestable(), findsNothing);
      expect(find.bySemanticsLabel('A long title that is cut'), findsNothing);
      expect(
        tester.getSize(find.byKey(const Key('seek'))).width,
        closeTo(splitSeekWidth(780), 0.01),
      );
      // Times and controls are complete and inside the strip.
      final strip = tester.getRect(find.byType(KNowPlayingStrip));
      for (final k in ['elapsed', 'total', 'controls', 'cover']) {
        final r = tester.getRect(find.byKey(Key(k)));
        expect(strip.contains(r.topLeft), isTrue, reason: k);
        expect(strip.contains(r.bottomRight - const Offset(1, 1)), isTrue);
      }
      handle.dispose();
    });

    testWidgets('780 at 200 % text: no overflow, bar not under 160', (
      tester,
    ) async {
      await pumpStrip(tester, width: 780, textScale: 2);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byKey(const Key('seek'))).width,
        greaterThanOrEqualTo(160),
      );
      final strip = tester.getRect(find.byType(KNowPlayingStrip));
      expect(strip.height, greaterThan(72));
      expect(
        tester.getRect(find.byKey(const Key('controls'))).right,
        lessThanOrEqualTo(strip.right),
      );
      expect(
        tester.getRect(find.byKey(const Key('total'))).right,
        lessThanOrEqualTo(
          tester.getRect(find.byKey(const Key('controls'))).left,
        ),
      );
    });
  });
}
