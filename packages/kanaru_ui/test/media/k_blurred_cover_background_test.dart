import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

// The mockup's ART palettes.
const _bright = [Color(0xFFF5F2EA), Color(0xFF8FD6DF), Color(0xFFF4A28C)];
const _dark = [Color(0xFF0D0809), Color(0xFFC3161F), Color(0xFF3A0D12)];
const _busy = [
  Color(0xFFE2297B),
  Color(0xFFF7C51E),
  Color(0xFF2B5BD8),
  Color(0xFF1AA974),
];

// A 1x1 transparent PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
  '60e6kgAAAABJRU5ErkJggg==',
);

void main() {
  group('blurredCoverScrimAlpha', () {
    double alpha(List<Color> p, Brightness b) =>
        blurredCoverScrimAlpha(p, brightness: b);

    test('a light palette needs the most, a dark one the start value', () {
      expect(alpha(_bright, Brightness.light), closeTo(0.60, 1e-9));
      expect(alpha(_bright, Brightness.dark), closeTo(0.60, 1e-9));
      expect(alpha(_dark, Brightness.light), closeTo(0.40, 1e-9));
      expect(alpha(_dark, Brightness.dark), closeTo(0.50, 1e-9));
    });

    test('a busy palette follows its brightest colour', () {
      expect(alpha(_busy, Brightness.light), closeTo(0.50, 1e-9));
      expect(alpha(_busy, Brightness.dark), closeTo(0.50, 1e-9));
    });

    test('an ink that needs more raises it; white cover caps at 0.90', () {
      const pale = Color(0xFFCCCCCC);
      final plain = alpha(const [Color(0xFFFFFFFF)], Brightness.dark);
      final withInk = blurredCoverScrimAlpha(
        const [Color(0xFFFFFFFF)],
        brightness: Brightness.dark,
        inks: const [pale],
      );
      expect(withInk, greaterThanOrEqualTo(plain));
      expect(withInk, lessThanOrEqualTo(0.90));
    });

    test('no palette gives the start value', () {
      expect(alpha(const [], Brightness.light), 0.40);
      expect(alpha(const [], Brightness.dark), 0.50);
    });
  });

  group('KBlurredCoverBackground', () {
    Widget host({
      ImageProvider? image,
      List<Color>? palette,
      Brightness brightness = Brightness.light,
      bool reduce = false,
    }) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: Theme(
        data: ThemeData(brightness: brightness),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 300,
            height: 100,
            child: KBlurredCoverBackground(
              image: image,
              palette: palette,
              child: Builder(
                builder: (context) => Text(
                  'Title',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('neutral surface only until image and palette are both there', (
      tester,
    ) async {
      await tester.pumpWidget(host());
      expect(find.byType(Image), findsNothing);
      await tester.pumpWidget(host(image: MemoryImage(_png)));
      expect(find.byType(Image), findsNothing, reason: 'no palette yet');
      await tester.pumpWidget(host(palette: _bright));
      expect(find.byType(Image), findsNothing, reason: 'no image yet');
      await tester.pumpWidget(host(image: MemoryImage(_png), palette: _bright));
      expect(find.byType(Image), findsOneWidget);
      await tester.pumpWidget(host());
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('foreground is white whatever the theme', (tester) async {
      for (final b in Brightness.values) {
        await tester.pumpWidget(host(brightness: b));
        final scheme = Theme.of(tester.element(find.text('Title'))).colorScheme;
        expect(scheme.onSurface, const Color(0xFFFFFFFF));
        expect(scheme.primary, const Color(0xFFFFFFFF));
        expect(scheme.onSurfaceVariant.a, closeTo(0.85, 0.01));
        expect(scheme.onPrimary.computeLuminance(), lessThan(0.05));
        final text = tester.widget<Text>(find.text('Title'));
        expect(text.style?.color, const Color(0xFFFFFFFF));
      }
    });

    testWidgets('a picture that fails to decode leaves the neutral surface, '
        'text still white', (tester) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          host(
            image: MemoryImage(Uint8List.fromList([1, 2, 3])),
            palette: _bright,
            brightness: Brightness.dark,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      tester.takeException();
      expect(find.byKey(blurredCoverFadeKey), findsNothing);
      final text = tester.widget<Text>(find.text('Title'));
      expect(text.style?.color, const Color(0xFFFFFFFF));
    });

    Future<double> opacityAfter(
      WidgetTester tester,
      Duration pumped, {
      required bool reduce,
    }) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          host(image: MemoryImage(_png), palette: _bright, reduce: reduce),
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      await tester.pump(pumped);
      return tester.widget<Opacity>(find.byKey(blurredCoverFadeKey)).opacity;
    }

    testWidgets('the picture fades in over the motion token', (tester) async {
      final mid = await opacityAfter(
        tester,
        KMotion.coverFade ~/ 2,
        reduce: false,
      );
      expect(mid, inExclusiveRange(0.0, 1.0));
      await tester.pump(KMotion.coverFade);
      expect(
        tester.widget<Opacity>(find.byKey(blurredCoverFadeKey)).opacity,
        1.0,
      );
    });

    testWidgets('with animations off the picture is there at once', (
      tester,
    ) async {
      final at = await opacityAfter(tester, Duration.zero, reduce: true);
      expect(at, 1.0);
    });
  });

  group('cover outline', () {
    Widget host(Widget child) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Theme(
          data: ThemeData(),
          child: Center(child: child),
        ),
      ),
    );

    BoxDecoration outline(WidgetTester tester) =>
        tester.widget<DecoratedBox>(find.byKey(kCoverOutlineKey)).decoration
            as BoxDecoration;

    const cover = KCover(image: null, size: 48, placeholderSeed: 'a');

    testWidgets('a cover in the backdrop has a 1 dp white 25 % outline', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const SizedBox(
            width: 100,
            height: 100,
            child: KBlurredCoverBackground(
              image: null,
              palette: null,
              child: cover,
            ),
          ),
        ),
      );
      final d = outline(tester);
      expect(d.shape, BoxShape.rectangle);
      expect(d.borderRadius, KRadius.sm);
      final side = (d.border! as Border).top;
      expect(side.width, 1);
      expect(side.color, const Color(0x40FFFFFF));
    });

    testWidgets('a round cover gets a round outline', (tester) async {
      await tester.pumpWidget(
        host(
          const KCoverOutlineScope(
            child: KCover(
              image: null,
              size: 48,
              placeholderSeed: 'a',
              circle: true,
            ),
          ),
        ),
      );
      expect(outline(tester).shape, BoxShape.circle);
    });

    testWidgets('a cover outside the backdrop has none', (tester) async {
      await tester.pumpWidget(host(cover));
      expect(find.byKey(kCoverOutlineKey), findsNothing);
    });
  });
}
