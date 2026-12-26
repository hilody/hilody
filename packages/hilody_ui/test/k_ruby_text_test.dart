import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  group('KRubyText', () {
    testWidgets('painter measures what build draws', (tester) async {
      const cases = [
        KRubyText(
          'Anh vẫn đứng chờ em ở cuối con đường ngập lá vàng mùa thu ấy',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        KRubyText(
          '夜空に光る星を見上げて君のことを思い出すよ',
          spans: [
            KRubySpan(start: 0, end: 2, text: 'よぞら'),
            KRubySpan(start: 3, end: 4, text: 'ひか'),
            KRubySpan(start: 5, end: 6, text: 'ほし'),
            KRubySpan(start: 8, end: 9, text: 'みあ'),
            KRubySpan(start: 11, end: 12, text: 'きみのなまえのながい'),
          ],
          style: TextStyle(fontSize: 24, height: 1.3),
          rubyGap: 2,
        ),
        KRubyText(
          'أنا أنتظرك في نهاية الطريق المليء بأوراق الخريف',
          textDirection: TextDirection.rtl,
          style: TextStyle(fontSize: 22),
        ),
      ];
      for (final scale in const [1.0, 2.0]) {
        for (final line in cases) {
          late BuildContext context;
          await tester.pumpWidget(
            host(
              Builder(
                builder: (c) => MediaQuery(
                  data: MediaQuery.of(c)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  // Scrolls, so a tall line is not cut to the screen.
                  child: SingleChildScrollView(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: 200,
                        child: Builder(
                          builder: (c) {
                            context = c;
                            return Align(
                              alignment: Alignment.topLeft,
                              child: line,
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          final painter = line.painter(context, maxWidth: 200);
          final drawn = tester.getSize(find.byWidget(line));
          expect(
            painter.height,
            closeTo(drawn.height, 0.01),
            reason: '${line.text} x$scale',
          );
          expect(
            painter.width,
            closeTo(drawn.width, 0.01),
            reason: '${line.text} x$scale',
          );
          expect(painter.computeLineMetrics().length, greaterThan(1));
          painter.dispose();
        }
      }
    });

    testWidgets('places ruby centered directly above its base text', (
      tester,
    ) async {
      const line = '夜空に光る星';
      const spans = [
        KRubySpan(start: 0, end: 2, text: 'よぞら'),
        KRubySpan(start: 3, end: 4, text: 'ひか'),
        KRubySpan(start: 5, end: 6, text: 'ほし'),
      ];

      await tester.pumpWidget(
        host(
          const Padding(
            padding: EdgeInsets.all(16),
            child: KRubyText(
              line,
              spans: spans,
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              readingScale: 0.50,
            ),
          ),
        ),
      );

      final ruby1 = tester.getRect(find.text('よぞら'));
      final base1 = tester.getRect(find.text('夜空'));
      expect(ruby1.bottom, lessThanOrEqualTo(base1.top + 0.5));
      expect(ruby1.center.dx, closeTo(base1.center.dx, 1.0));

      final ruby2 = tester.getRect(find.text('ひか'));
      final base2 = tester.getRect(find.text('光'));
      expect(ruby2.bottom, lessThanOrEqualTo(base2.top + 0.5));
      expect(ruby2.center.dx, closeTo(base2.center.dx, 1.0));
      expect(base2.left, greaterThan(base1.right));

      final ruby3 = tester.getRect(find.text('ほし'));
      final base3 = tester.getRect(find.text('星'));
      expect(ruby3.bottom, lessThanOrEqualTo(base3.top + 0.5));
      expect(ruby3.center.dx, closeTo(base3.center.dx, 1.0));
      expect(base3.left, greaterThan(base2.right));

      // Semantics exposes the clean base line without stuttering ruby text.
      expect(find.bySemanticsLabel(line), findsOneWidget);
    });

    testWidgets('sizes ruby at 0.84 * readingScale of the base font size', (
      tester,
    ) async {
      for (final scale in const [0.42, 0.50, 0.60]) {
        await tester.pumpWidget(
          host(
            KRubyText(
              '夜空',
              spans: const [KRubySpan(start: 0, end: 2, text: 'よぞら')],
              style: const TextStyle(fontSize: 25),
              readingScale: scale,
            ),
          ),
        );
        final rubyWidget = tester.widget<Text>(find.text('よぞら'));
        expect(
          rubyWidget.style?.fontSize,
          closeTo(25 * scale * KRubyText.rubySizeRatio, 0.001),
        );
      }
    });

    testWidgets('keeps ruby attached to its base cluster across line wraps', (
      tester,
    ) async {
      const line = '夜空に光る星と君の声が聞こえる';
      const spans = [
        KRubySpan(start: 0, end: 2, text: 'よぞら'),
        KRubySpan(start: 3, end: 4, text: 'ひか'),
        KRubySpan(start: 5, end: 6, text: 'ほし'),
        KRubySpan(start: 7, end: 8, text: 'きみ'),
        KRubySpan(start: 9, end: 10, text: 'こえ'),
        KRubySpan(start: 11, end: 12, text: 'き'),
      ];

      await tester.pumpWidget(
        host(
          const Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 150,
              child: KRubyText(
                line,
                spans: spans,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ),
      );

      final firstBase = tester.getRect(find.text('夜空'));
      final lastBase = tester.getRect(find.text('聞'));
      // Confirm line wrapping actually happened.
      expect(lastBase.top, greaterThan(firstBase.bottom));

      // Every ruby stays directly above and horizontally centered on its own base.
      const pairs = [
        ('夜空', 'よぞら'),
        ('光', 'ひか'),
        ('星', 'ほし'),
        ('君', 'きみ'),
        ('声', 'こえ'),
        ('聞', 'き'),
      ];
      for (final (base, ruby) in pairs) {
        final bRect = tester.getRect(find.text(base));
        final rRect = tester.getRect(find.text(ruby));
        expect(rRect.bottom, lessThanOrEqualTo(bRect.top + 0.5));
        expect((bRect.top - rRect.bottom).abs(), lessThan(4.0));
        expect(rRect.center.dx, closeTo(bRect.center.dx, 1.5));
      }
    });

    testWidgets(
      'handles UTF-16 surrogate pairs and rejects mid-surrogate spans',
      (tester) async {
        // U+20B9F (𠮟) occupies 2 UTF-16 code units: indices 0..2.
        const text = '\u{20B9F}る';
        expect(text.length, 3);

        await tester.pumpWidget(
          host(
            const KRubyText(
              text,
              spans: [KRubySpan(start: 0, end: 2, text: 'しか')],
              style: TextStyle(fontSize: 24),
            ),
          ),
        );
        expect(find.text('しか'), findsOneWidget);
        expect(find.text('\u{20B9F}'), findsOneWidget);
        final rRect = tester.getRect(find.text('しか'));
        final bRect = tester.getRect(find.text('\u{20B9F}'));
        expect(rRect.bottom, lessThanOrEqualTo(bRect.top + 0.5));

        // Mid-surrogate span (0..1) degrades safely to plain text without throwing.
        await tester.pumpWidget(
          host(
            const KRubyText(
              text,
              spans: [KRubySpan(start: 0, end: 1, text: 'bad')],
              style: TextStyle(fontSize: 24),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('bad'), findsNothing);
        expect(find.text(text), findsOneWidget);
      },
    );

    testWidgets('scales ruby clusters and adjacent kana linearly at 200%', (
      tester,
    ) async {
      const line = '夜空に光';
      const spans = [
        KRubySpan(start: 0, end: 2, text: 'よぞら'),
        KRubySpan(start: 3, end: 4, text: 'ひか'),
      ];

      Future<({Rect base, Rect ruby, double kanaWidth, double totalWidth})>
      measure(double scale) async {
        await tester.pumpWidget(
          host(
            const Align(
              alignment: Alignment.topLeft,
              child: KRubyText(
                line,
                spans: spans,
                style: TextStyle(fontSize: 20, height: 1.0),
                readingScale: 0.50,
              ),
            ),
            textScale: scale,
          ),
        );
        final base1 = tester.getRect(find.text('夜空'));
        final ruby1 = tester.getRect(find.text('よぞら'));
        final base2 = tester.getRect(find.text('光'));
        final total = tester.getRect(find.byType(KRubyText));
        return (
          base: base1,
          ruby: ruby1,
          kanaWidth: base2.left - base1.right,
          totalWidth: total.width,
        );
      }

      final s1 = await measure(1.0);
      final s2 = await measure(2.0);

      // Cluster scales 2x (not 4x) at 200% text scale.
      expect(s2.base.height, closeTo(s1.base.height * 2, 1.0));
      expect(s2.base.width, closeTo(s1.base.width * 2, 1.5));
      expect(s2.ruby.height, closeTo(s1.ruby.height * 2, 1.0));
      expect(s2.ruby.width, closeTo(s1.ruby.width * 2, 1.5));

      // Adjacent kana scales at the exact same 2x ratio as the ruby cluster.
      expect(s1.kanaWidth, greaterThan(0));
      expect(s2.kanaWidth, closeTo(s1.kanaWidth * 2, 1.5));
      expect(s2.totalWidth, closeTo(s1.totalWidth * 2, 2.5));
    });

    testWidgets('lays out cleanly at 200% text scale without overflow', (
      tester,
    ) async {
      const line = '夜空に光る星と君の声';
      const spans = [
        KRubySpan(start: 0, end: 2, text: 'よぞら'),
        KRubySpan(start: 3, end: 4, text: 'ひか'),
        KRubySpan(start: 5, end: 6, text: 'ほし'),
        KRubySpan(start: 7, end: 8, text: 'きみ'),
        KRubySpan(start: 9, end: 10, text: 'こえ'),
      ];

      await tester.pumpWidget(
        host(
          const Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 280,
              child: KRubyText(
                line,
                spans: spans,
                style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700),
                readingScale: 0.60,
              ),
            ),
          ),
          textScale: 2.0,
        ),
      );

      expect(tester.takeException(), isNull);
      final rRect = tester.getRect(find.text('よぞら'));
      final bRect = tester.getRect(find.text('夜空'));
      expect(rRect.bottom, lessThanOrEqualTo(bRect.top + 0.5));
      expect(rRect.right, lessThanOrEqualTo(280 + 0.5));
      expect(bRect.right, lessThanOrEqualTo(280 + 0.5));
    });

    testWidgets('falls back to plain Text when spans are empty or invalid', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const KRubyText('さよなら', style: TextStyle(fontSize: 20))),
      );
      expect(find.text('さよなら'), findsOneWidget);

      // Overlapping spans drop ruby cleanly.
      await tester.pumpWidget(
        host(
          const KRubyText(
            '夜空',
            spans: [
              KRubySpan(start: 0, end: 2, text: 'a'),
              KRubySpan(start: 1, end: 2, text: 'b'),
            ],
            style: TextStyle(fontSize: 20),
          ),
        ),
      );
      expect(find.text('a'), findsNothing);
      expect(find.text('夜空'), findsOneWidget);
    });

    testWidgets('applies locale to base text, ruby text, and plain fallback', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const KRubyText(
            '夜空に光る',
            spans: [KRubySpan(start: 0, end: 2, text: 'よぞら')],
            style: TextStyle(fontSize: 24),
            locale: Locale('ja'),
          ),
        ),
      );

      final rubyWidget = tester.widget<Text>(find.text('よぞら'));
      final baseWidget = tester.widget<Text>(find.text('夜空'));
      final richText = tester.widget<RichText>(
        find
            .descendant(
              of: find.byType(KRubyText),
              matching: find.byType(RichText),
            )
            .first,
      );
      expect(rubyWidget.locale, const Locale('ja'));
      expect(rubyWidget.style?.locale, const Locale('ja'));
      expect(baseWidget.locale, const Locale('ja'));
      expect(baseWidget.style?.locale, const Locale('ja'));
      expect(richText.locale, const Locale('ja'));

      // Plain fallback (no spans) also forwards locale.
      await tester.pumpWidget(
        host(
          const KRubyText(
            'さよなら',
            style: TextStyle(fontSize: 24),
            locale: Locale('ja'),
          ),
        ),
      );
      final plainWidget = tester.widget<Text>(find.text('さよなら'));
      expect(plainWidget.locale, const Locale('ja'));
      expect(plainWidget.style?.locale, const Locale('ja'));
    });
  });
}
