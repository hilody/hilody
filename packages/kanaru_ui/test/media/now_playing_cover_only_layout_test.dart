import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const _title = TextStyle(fontSize: 26, fontWeight: FontWeight.bold);
const _line = TextStyle(fontSize: 16);

Future<SplitMetrics> _pump(
  WidgetTester tester, {
  required Size body,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = body;
  addTearDown(tester.view.reset);
  late SplitMetrics seen;
  await tester.pumpWidget(
    host(
      NowPlayingCoverOnlyLayout(
        titleStyle: _title,
        lineStyle: _line,
        seekHeight: seekBandHeight,
        columnBuilder: (context, m) {
          seen = m;
          return SizedBox(height: m.blockHeight);
        },
      ),
      textScale: textScale,
    ),
  );
  return seen;
}

void main() {
  group('seek length', () {
    test('is the inner width of the split column at every window width', () {
      expect(splitSeekWidth(1200), 504 - 48);
      expect(splitSeekWidth(1280), 537.6 - 48);
      expect(splitSeekWidth(1920), 600 - 48);
      expect(splitSeekWidth(500), 300 - 48);
    });
  });

  group('cover-only geometry', () {
    testWidgets('1920 x 1016: the cover follows the height, square', (
      tester,
    ) async {
      final m = await _pump(tester, body: const Size(1920, 1016));
      final reserve = splitReserve(
        TextScaler.noScaling,
        titleStyle: _title,
        lineStyle: _line,
        seekHeight: seekBandHeight,
        timeRowHeight: 16,
      );
      expect(m.coverSide, 1016 - reserve - 32);
      expect(m.coverSide, greaterThan(500));
      expect(m.blockHeight, m.coverSide + reserve);
      expect(m.blockWidth, m.coverSide > 560 ? m.coverSide : 560);
      expect(m.seekWidth, splitSeekWidth(1920));
    });

    testWidgets('2560 x 1376 has no 500 cap and keeps the margins', (
      tester,
    ) async {
      final m = await _pump(tester, body: const Size(2560, 1376));
      expect(m.coverSide, greaterThan(800));
      expect(m.coverSide, lessThanOrEqualTo(2560 - 64));
      expect(m.seekWidth, 552);
    });

    testWidgets('at 1200 the title block is 560 wide', (tester) async {
      final m = await _pump(tester, body: const Size(1200, 736));
      expect(m.coverSide, lessThan(560));
      expect(m.blockWidth, 560);
      expect(m.seekWidth, 456);
    });

    testWidgets('a short window gives the minimum cover of 96', (tester) async {
      final m = await _pump(tester, body: const Size(1200, 300));
      expect(m.coverSide, 96);
    });

    testWidgets('a narrow body shortens the seek to the block', (tester) async {
      final m = await _pump(tester, body: const Size(500, 900));
      expect(m.blockWidth, 436);
      expect(m.seekWidth, lessThanOrEqualTo(m.blockWidth));
    });

    testWidgets('the cover shrinks with the text scale', (tester) async {
      final normal = await _pump(tester, body: const Size(1200, 900));
      final big = await _pump(
        tester,
        body: const Size(1200, 900),
        textScale: 2,
      );
      expect(big.coverSide, lessThan(normal.coverSide));
    });
  });
}
