import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/nunito.dart';

const _names = ['Queue', 'Ask AI', 'Sleep', 'Sound'];

/// Four tiles with [captions] as their texts; [known] is what the row
/// measures (the captions, plus a widest value of a ticking one).
Widget _row({
  required double width,
  List<String> captions = _names,
  List<String>? known,
  double textScale = 1,
  bool boldText = false,
}) => host(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: KActionTileRow(
        captions: known ?? captions,
        tiles: [
          for (var i = 0; i < captions.length; i++)
            KActionTile(
              icon: KIcons.sleepTimer,
              caption: captions[i],
              tooltip: 'tile $i',
              onPressed: () {},
            ),
        ],
      ),
    ),
  ),
  textScale: textScale,
  boldText: boldText,
);

/// Width the caption [text] takes (read from a row wide enough to draw it).
Future<double> _width(
  WidgetTester tester,
  String text, {
  double scale = 1,
  bool bold = false,
}) async {
  await tester.pumpWidget(
    _row(
      width: 2000,
      captions: [text, text, text, text],
      textScale: scale,
      boldText: bold,
    ),
  );
  return tester.getSize(find.text(text).first).width;
}

/// Row width whose tiles are [tile] wide.
double _rowFor(double tile) => 4 * tile + 3 * 8;

bool _shown(WidgetTester tester) => find.byType(Text).evaluate().isNotEmpty;

/// A widget test in a window wide enough for the widest row of this file.
void _test(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (tester) async {
      useWindow(tester, const Size(4000, 800));
      await body(tester);
    });

void main() {
  _test('four equal tiles, 56 high, 8 apart', (tester) async {
    await tester.pumpWidget(_row(width: 800));
    final tiles = [
      for (final e in find.byType(KActionTile).evaluate())
        tester.getRect(find.byElementPredicate((x) => x == e)),
    ];
    expect(tiles, hasLength(4));
    for (final r in tiles) {
      expect(r.height, 56);
      expect(r.width, (800 - 24) / 4);
    }
    for (var i = 1; i < 4; i++) {
      expect(tiles[i].left - tiles[i - 1].right, 8);
    }
  });

  _test('captions fit exactly: shown; 1 dp less: none on any tile', (
    tester,
  ) async {
    final widest = await _width(tester, 'Ask AI');
    final needed = widest + 2 * KActionTile.captionAir;
    await tester.pumpWidget(_row(width: _rowFor(needed)));
    expect(find.byType(Text), findsNWidgets(4));
    await tester.pumpWidget(_row(width: _rowFor(needed - 1)));
    expect(_shown(tester), isFalse);
  });

  _test('keeps 2 dp free at each side of the widest caption', (tester) async {
    final widest = await _width(tester, 'Ask AI');
    await tester.pumpWidget(_row(width: _rowFor(widest + 4)));
    final text = tester.getRect(find.text('Ask AI'));
    final tile = tester.getRect(find.byType(KActionTile).at(1));
    expect(text.left - tile.left, greaterThanOrEqualTo(2 - 0.001));
    expect(tile.right - text.right, greaterThanOrEqualTo(2 - 0.001));
  });

  _test('one long caption hides all four, the icons stay centred', (
    tester,
  ) async {
    final long = await _width(tester, 'A caption far too long');
    final short = await _width(tester, 'Ask AI');
    // Wide enough for the short ones, too narrow for the long one.
    final tile = (long + short) / 2 + 4;
    await tester.pumpWidget(_row(width: _rowFor(tile)));
    expect(find.byType(Text), findsNWidgets(4));
    await tester.pumpWidget(
      _row(
        width: _rowFor(tile),
        captions: ['Queue', 'Ask AI', 'A caption far too long', 'Sound'],
      ),
    );
    expect(_shown(tester), isFalse);
    for (var i = 0; i < 4; i++) {
      final box = tester.getRect(find.byType(KActionTile).at(i));
      expect(
        tester.getCenter(find.byIcon(KIcons.sleepTimer).at(i)),
        box.center,
      );
    }
  });

  _test('a hidden caption leaves no ellipsis anywhere', (tester) async {
    await tester.pumpWidget(_row(width: 120));
    expect(_shown(tester), isFalse);
    expect(find.textContaining('…'), findsNothing);
  });

  group('text scale', () {
    _test('130 % and 150 % still fit a wide tile', (tester) async {
      for (final scale in [1.3, 1.5]) {
        await tester.pumpWidget(_row(width: 2000, textScale: scale));
        expect(find.byType(Text), findsNWidgets(4), reason: '$scale');
      }
    });

    _test('the width is measured with the scale it is drawn with', (
      tester,
    ) async {
      for (final scale in [1.3, 1.5]) {
        final needed =
            await _width(tester, 'Ask AI', scale: scale) +
            2 * KActionTile.captionAir;
        await tester.pumpWidget(_row(width: _rowFor(needed), textScale: scale));
        expect(find.byType(Text), findsNWidgets(4), reason: 'fit $scale');
        await tester.pumpWidget(
          _row(width: _rowFor(needed - 1), textScale: scale),
        );
        expect(_shown(tester), isFalse, reason: 'less $scale');
      }
    });

    _test('height limit: the line of 24 fits, a taller one hides all', (
      tester,
    ) async {
      // 150 %: 24 + 4 + 24 + 2 * 2 = 56 exactly.
      await tester.pumpWidget(_row(width: 3000, textScale: 1.5));
      expect(find.byType(Text), findsNWidgets(4));
      await tester.pumpWidget(_row(width: 3000, textScale: 1.6));
      expect(_shown(tester), isFalse);
      // The tile stays 56 high, the icon stays centred.
      final box = tester.getRect(find.byType(KActionTile).first);
      expect(box.height, 56);
      expect(
        tester.getCenter(find.byIcon(KIcons.sleepTimer).first),
        box.center,
      );
    });

    _test('200 % and 1.9: none, whatever the width', (tester) async {
      // Short of 200 % the height already hides them (line of 30 at 1.9).
      for (final scale in [1.9, 2.0, 3.0]) {
        await tester.pumpWidget(_row(width: 3000, textScale: scale));
        expect(_shown(tester), isFalse, reason: '$scale');
      }
    });
  });

  _test('a ticking caption does not flip the decision', (tester) async {
    // The widest value of the run is known to the row; the caption counts
    // down through shorter ones.
    final widest = await _width(tester, '0:00:00');
    final room = widest + 2 * KActionTile.captionAir;
    for (final text in ['1:29:41', '1:00:00', '59:59', '9:59']) {
      await tester.pumpWidget(
        _row(
          width: _rowFor(room),
          captions: ['Queue', 'Ask AI', text, 'Sound'],
          known: ['Queue', 'Ask AI', 'Sleep', '0:00:00', 'Sound'],
        ),
      );
      expect(find.byType(Text), findsNWidgets(4), reason: text);
    }
    // One dp less: hidden for the whole run, not only at the long values.
    for (final text in ['1:29:41', '9:59']) {
      await tester.pumpWidget(
        _row(
          width: _rowFor(room - 1),
          captions: ['Queue', 'Ask AI', text, 'Sound'],
          known: ['Queue', 'Ask AI', 'Sleep', '0:00:00', 'Sound'],
        ),
      );
      expect(_shown(tester), isFalse, reason: text);
    }
  });

  _test('tiles rebuild only when the decision flips, not on a new '
      'captions list', (tester) async {
    var builds = 0;
    final tiles = [
      _Probe(() => builds++),
      for (var i = 0; i < 3; i++) const SizedBox(height: 56),
    ];
    Widget row(List<String> captions, double width) => host(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: KActionTileRow(captions: captions, tiles: tiles),
        ),
      ),
    );
    await tester.pumpWidget(row(['a', 'b'], 800));
    expect(builds, 1);
    // An equal list in a new object, as every tick of a parent would give.
    await tester.pumpWidget(row(['a', 'b'], 800));
    await tester.pumpWidget(row(['a', 'b'], 800));
    expect(builds, 1);
    // No longer fits: the decision flips and the tile reads it once.
    await tester.pumpWidget(row(['a', 'b'], 60));
    expect(builds, 2);
    await tester.pumpWidget(row(['a', 'b'], 61));
    expect(builds, 2);
  });

  _test('a tile outside a row shows its caption', (tester) async {
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 120,
            child: KActionTile(
              icon: KIcons.sleepTimer,
              caption: 'Sleep',
              tooltip: 't',
              onPressed: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Sleep'), findsOneWidget);
  });

  group('system bold text, with the real Nunito Bold', () {
    setUpAll(loadBundledNunito);

    _test('measures the bold the Text draws: a width that fits regular but '
        'not bold hides all four only in bold', (tester) async {
      final regular = await _width(tester, 'Ask AI');
      final bold = await _width(tester, 'Ask AI', bold: true);
      expect(bold, greaterThan(regular + 0.5), reason: 'Nunito Bold is wider');
      final tile = (regular + bold) / 2 + 2 * KActionTile.captionAir;
      await tester.pumpWidget(_row(width: _rowFor(tile)));
      expect(find.byType(Text), findsNWidgets(4));
      await tester.pumpWidget(_row(width: _rowFor(tile), boldText: true));
      expect(_shown(tester), isFalse);
      // The caption of a tile that fits bold is not cut.
      await tester.pumpWidget(
        _row(width: _rowFor(bold + 2 * KActionTile.captionAir), boldText: true),
      );
      expect(find.byType(Text), findsNWidgets(4));
    });

    _test('switching the setting measures again', (tester) async {
      final regular = await _width(tester, 'Ask AI');
      final bold = await _width(tester, 'Ask AI', bold: true);
      final width = _rowFor((regular + bold) / 2 + 2 * KActionTile.captionAir);
      await tester.pumpWidget(_row(width: width));
      expect(find.byType(Text), findsNWidgets(4));
      await tester.pumpWidget(_row(width: width, boldText: true));
      expect(_shown(tester), isFalse);
      await tester.pumpWidget(_row(width: width));
      expect(find.byType(Text), findsNWidgets(4));
    });
  });
}

/// A tile stand-in that counts its builds and reads the decision.
class _Probe extends StatelessWidget {
  const _Probe(this.onBuild);

  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    KActionTileRow.captionsShown(context);
    onBuild();
    return const SizedBox(height: 56);
  }
}
