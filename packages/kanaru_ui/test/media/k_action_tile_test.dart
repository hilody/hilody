import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

/// Width [text] takes in the tile: read from a tile wide enough to draw it,
/// so the number is the one the tile itself measures.
Future<double> _textWidth(
  WidgetTester tester,
  String text, {
  double scale = 1,
}) async {
  await tester.pumpWidget(_tile(width: 400, label: text, textScale: scale));
  return tester.getSize(find.text(text)).width;
}

Widget _tile({
  required double width,
  String? label = '23:41',
  String? widest,
  double textScale = 1,
  bool active = true,
  bool held = false,
  VoidCallback? onPressed,
}) => host(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: KActionTile(
        icon: KIcons.sleepTimer,
        label: label,
        widestLabel: widest,
        active: active,
        held: held,
        tooltip: 'Sleep timer',
        onPressed: onPressed ?? () {},
      ),
    ),
  ),
  textScale: textScale,
);

final _labelFinder = find.text('23:41');

void main() {
  testWidgets('is 52 high and one button', (tester) async {
    await tester.pumpWidget(_tile(width: 100));
    expect(tester.getSize(find.byType(KActionTile)), const Size(100, 52));
    expect(
      tester.getSemantics(find.byType(KActionTile)),
      isSemantics(
        label: 'Sleep timer',
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
        isFocusable: true,
      ),
    );
  });

  testWidgets('shows the label only from 72 dp wide, when glyph, gap and the '
      'widest label fit', (tester) async {
    // Below 72 the label is dropped even when it would fit.
    await tester.pumpWidget(_tile(width: 71, label: '1'));
    expect(find.text('1'), findsNothing);
    // 72 wide and the label fits.
    await tester.pumpWidget(_tile(width: 72, label: '1'));
    expect(find.text('1'), findsOneWidget);
    // 72 wide but 24 + 6 + the label does not fit.
    final needed =
        24 + 6 + await _textWidth(tester, '23:41') + 2 * KActionTile.labelInset;
    expect(needed, greaterThan(72));
    await tester.pumpWidget(_tile(width: 72));
    expect(_labelFinder, findsNothing);
    // Exactly enough (glyph, gap, label and 2 dp free on each side), and one
    // dp short: icon only.
    await tester.pumpWidget(_tile(width: needed));
    expect(_labelFinder, findsOneWidget);
    await tester.pumpWidget(_tile(width: needed - 1));
    expect(_labelFinder, findsNothing);
  });

  testWidgets('a label that is not the widest of its run keeps the same room '
      'and hides with the widest one', (tester) async {
    final widest = '0:00:00';
    final room =
        24 + 6 + await _textWidth(tester, widest) + 2 * KActionTile.labelInset;
    // The label "23:41" would fit, the widest "0:00:00" does not: no flicker,
    // the label stays hidden for the whole run.
    await tester.pumpWidget(_tile(width: room - 1, widest: widest));
    expect(_labelFinder, findsNothing);
    await tester.pumpWidget(_tile(width: room, widest: widest));
    expect(_labelFinder, findsOneWidget);
    // Ticking down to a shorter text moves nothing.
    final before = tester.getTopLeft(find.byIcon(KIcons.sleepTimer));
    await tester.pumpWidget(_tile(width: room, label: '9:59', widest: widest));
    expect(tester.getTopLeft(find.byIcon(KIcons.sleepTimer)), before);
  });

  testWidgets('no label from 200 % text, whatever the width', (tester) async {
    await tester.pumpWidget(_tile(width: 300, textScale: 2));
    expect(_labelFinder, findsNothing);
    await tester.pumpWidget(_tile(width: 300, textScale: 1.9));
    expect(_labelFinder, findsOneWidget);
  });

  testWidgets('measures with the text scale it is drawn with', (tester) async {
    final room =
        24 +
        6 +
        await _textWidth(tester, '23:41', scale: 1.5) +
        2 * KActionTile.labelInset;
    await tester.pumpWidget(_tile(width: room - 1, textScale: 1.5));
    expect(_labelFinder, findsNothing);
    await tester.pumpWidget(_tile(width: room, textScale: 1.5));
    expect(_labelFinder, findsOneWidget);
  });

  testWidgets('disabled: no tap, still named and explained', (tester) async {
    await tester.pumpWidget(
      host(
        const Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 90,
            child: KActionTile(
              icon: KIcons.sleepTimer,
              tooltip: 'Sound · Coming soon',
              onPressed: null,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(KActionTile));
    expect(tester.takeException(), isNull);
    expect(
      tester.getSemantics(find.byType(KActionTile)),
      isSemantics(
        label: 'Sound · Coming soon',
        isButton: true,
        isEnabled: false,
      ),
    );
    // The tooltip carries the reason on a hold.
    expect(
      find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'Sound · Coming soon',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a tap anywhere on the tile presses it', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_tile(width: 100, onPressed: () => taps++));
    final box = tester.getRect(find.byType(KActionTile));
    await tester.tapAt(box.topLeft + const Offset(2, 2));
    await tester.tapAt(box.bottomRight - const Offset(2, 2));
    expect(taps, 2);
  });

  testWidgets('active and held colour the glyph', (tester) async {
    Color glyph() => tester.widget<Icon>(find.byIcon(KIcons.sleepTimer)).color!;
    await tester.pumpWidget(_tile(width: 100));
    final scheme = Theme.of(tester.element(find.byType(KActionTile)))
        .colorScheme;
    expect(glyph(), scheme.primary);
    await tester.pumpWidget(_tile(width: 100, held: true));
    expect(glyph(), scheme.onSurfaceVariant.withValues(alpha: 0.7));
    await tester.pumpWidget(_tile(width: 100, active: false));
    expect(glyph(), scheme.onSurfaceVariant);
  });

  testWidgets('the label is primary when active and onSurfaceVariant at 70 % '
      'when held', (tester) async {
    Color? labelColor() => tester.widget<Text>(_labelFinder).style?.color;
    await tester.pumpWidget(_tile(width: 300));
    final scheme = Theme.of(tester.element(find.byType(KActionTile)))
        .colorScheme;
    expect(labelColor(), scheme.primary);
    await tester.pumpWidget(_tile(width: 300, held: true));
    expect(labelColor(), scheme.onSurfaceVariant.withValues(alpha: 0.7));
  });
}
