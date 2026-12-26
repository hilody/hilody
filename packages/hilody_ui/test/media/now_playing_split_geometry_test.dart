import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

const _title = TextStyle(fontSize: 26, fontWeight: FontWeight.bold);
const _line = TextStyle(fontSize: 16);

double _reserve(TextScaler s, {double seek = 48, double timeRow = 16}) =>
    splitReserve(
      s,
      titleStyle: _title,
      lineStyle: _line,
      seekHeight: seek,
      timeRowHeight: timeRow,
    );

void main() {
  group('column width', () {
    test('is 42 % of the body', () {
      expect(splitColumnWidth(1000), closeTo(420, 1e-9));
    });

    test('is clamped to 300..600', () {
      expect(splitColumnWidth(500), 300);
      expect(splitColumnWidth(1100), closeTo(462, 1e-9));
      expect(splitColumnWidth(2000), 600);
      expect(splitColumnWidth(1500), 600);
    });
  });

  group('cover side', () {
    final reserve = _reserve(TextScaler.noScaling);

    test('never above 500, whatever the room', () {
      expect(
        splitCoverSide(innerWidth: 900, bodyHeight: 3000, reserve: reserve),
        500,
      );
    });

    test('never above the column width', () {
      expect(
        splitCoverSide(innerWidth: 300, bodyHeight: 3000, reserve: reserve),
        300,
      );
    });

    test('is what the height leaves after the fixed reserve and padding', () {
      final side = splitCoverSide(
        innerWidth: 400,
        bodyHeight: 700,
        reserve: reserve,
      );
      expect(side, 700 - reserve - splitColumnPadding.vertical);
    });

    test('never below 96', () {
      expect(
        splitCoverSide(innerWidth: 400, bodyHeight: 100, reserve: reserve),
        96,
      );
      expect(
        splitCoverSide(innerWidth: 40, bodyHeight: 700, reserve: reserve),
        96,
      );
    });
  });

  group('reserve', () {
    test(
      'adds the gaps, two title lines, two lines, seek, time row and transport',
      () {
        final text = splitTextReserve(
          TextScaler.noScaling,
          titleStyle: _title,
          lineStyle: _line,
        );
        // 2 x ceil(26 * 1.2) + 8 + 20 + 8 + 20.
        expect(text, 2 * 32 + 8 + 20 + 8 + 20);
        expect(
          _reserve(TextScaler.noScaling),
          24 + text + 16 + 48 + 16 + 4 + 52,
        );
      },
    );

    test('follows the text scale', () {
      final normal = _reserve(TextScaler.noScaling);
      final big = _reserve(const TextScaler.linear(1.5));
      expect(big, greaterThan(normal));
      // Only the text part grows.
      final text = splitTextReserve(
        const TextScaler.linear(1.5),
        titleStyle: _title,
        lineStyle: _line,
      );
      expect(
        big - normal,
        text -
            splitTextReserve(
              TextScaler.noScaling,
              titleStyle: _title,
              lineStyle: _line,
            ),
      );
    });

    test('a taller seek slot shrinks the cover by the same amount', () {
      final a = splitCoverSide(
        innerWidth: 500,
        bodyHeight: 700,
        reserve: _reserve(TextScaler.noScaling, seek: 24),
      );
      final b = splitCoverSide(
        innerWidth: 500,
        bodyHeight: 700,
        reserve: _reserve(TextScaler.noScaling, seek: 48),
      );
      expect(a - b, 24);
    });

    test('a taller time row shrinks the cover by the same amount', () {
      final a = splitCoverSide(
        innerWidth: 500,
        bodyHeight: 700,
        reserve: _reserve(TextScaler.noScaling, timeRow: 16),
      );
      final b = splitCoverSide(
        innerWidth: 500,
        bodyHeight: 700,
        reserve: _reserve(TextScaler.noScaling, timeRow: 32),
      );
      expect(a - b, 16);
    });
  });

  group('cover-only controls inset', () {
    final reserve = _reserve(TextScaler.noScaling);
    final controls = splitControlsHeight(seekHeight: 48, timeRowHeight: 16);

    test('the controls are the end of the reserve', () {
      expect(controls, lessThan(reserve));
      expect(controls, 48 + 16 + splitTransportGap + splitTransportHeight);
    });

    test('a block that fills the body: padding plus the controls', () {
      final inset = coverOnlyControlsInset(
        bodyWidth: 1920,
        bodyHeight: 1000,
        reserve: reserve,
        controlsHeight: controls,
      );
      expect(inset, 16 + controls);
    });

    test('a cover held back by the width leaves room under the block', () {
      final inset = coverOnlyControlsInset(
        bodyWidth: 700,
        bodyHeight: 2000,
        reserve: reserve,
        controlsHeight: controls,
      );
      final block = 700 - 2 * coverOnlySideMargin + reserve;
      expect(inset, closeTo(16 + (2000 - 32 - block) / 2 + controls, 1e-9));
      expect(inset, greaterThan(16 + controls));
    });

    test('a block scaled down to a short body scales the controls too', () {
      final inset = coverOnlyControlsInset(
        bodyWidth: 1920,
        bodyHeight: 400,
        reserve: reserve,
        controlsHeight: controls,
      );
      final block = splitCoverMinSide + reserve;
      final scale = (400 - 32) / block;
      expect(inset, closeTo(16 + controls * scale, 1e-9));
      expect(inset, lessThan(16 + controls));
    });
  });

  testWidgets('the block does not depend on how long the title is', (
    tester,
  ) async {
    final seen = <SplitMetrics>[];
    for (final title in ['Short', 'A title long enough to wrap ' * 4]) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: NowPlayingSplitLayout(
            columnBuilder: (_, metrics) {
              seen.add(metrics);
              return OverflowBox(
                alignment: Alignment.topCenter,
                maxHeight: double.infinity,
                child: Text(title, maxLines: 2, style: _title),
              );
            },
            pane: const SizedBox(),
            titleStyle: _title,
            lineStyle: _line,
            seekHeight: 48,
          ),
        ),
      );
    }
    expect(seen.last.coverSide, seen.first.coverSide);
    expect(seen.last.blockHeight, seen.first.blockHeight);
    // Room for both title lines, though the first title takes one.
    expect(
      seen.first.blockHeight - seen.first.coverSide,
      greaterThan(
        splitTextReserve(
          TextScaler.noScaling,
          titleStyle: _title,
          lineStyle: _line,
        ),
      ),
    );
  });
}
