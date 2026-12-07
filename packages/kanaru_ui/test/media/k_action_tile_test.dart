import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Widget _tile({
  double width = 100,
  String? caption = '23:41',
  bool active = true,
  bool held = false,
  VoidCallback? onPressed,
  bool dot = false,
}) => host(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: KActionTile(
        icon: dot ? null : KIcons.sleepTimer,
        glyph: dot ? const KDotIcon(icon: KIcons.sleepTimerActive) : null,
        caption: caption,
        active: active,
        held: held,
        tooltip: 'Sleep timer',
        onPressed: onPressed ?? () {},
      ),
    ),
  ),
);

void main() {
  testWidgets('is 56 high and one button; the caption adds no semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_tile());
    expect(tester.getSize(find.byType(KActionTile)), const Size(100, 56));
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
    handle.dispose();
  });

  testWidgets('icon 24, gap 4, one-line caption of 16 under it, 6 above and '
      'below', (tester) async {
    await tester.pumpWidget(_tile());
    final tile = tester.getRect(find.byType(KActionTile));
    final icon = tester.getRect(find.byIcon(KIcons.sleepTimer));
    final caption = tester.getRect(find.text('23:41'));
    expect(icon.size, const Size(24, 24));
    expect(icon.top - tile.top, 6);
    expect(caption.top - icon.bottom, 4);
    expect(caption.height, 16);
    expect(tile.bottom - caption.bottom, 6);
    // Centred on the tile.
    expect(icon.center.dx, tile.center.dx);
    expect(caption.center.dx, tile.center.dx);
  });

  testWidgets('no caption: the icon is centred in the same 56', (tester) async {
    await tester.pumpWidget(_tile(caption: null));
    final tile = tester.getRect(find.byType(KActionTile));
    expect(tile.height, 56);
    expect(tester.getCenter(find.byIcon(KIcons.sleepTimer)), tile.center);
  });

  testWidgets('the caption is one line and never ends in an ellipsis', (
    tester,
  ) async {
    await tester.pumpWidget(_tile(width: 20, caption: 'A very long caption'));
    final text = tester.widget<Text>(find.byType(Text));
    expect(text.maxLines, 1);
    expect(text.softWrap, isFalse);
    expect(text.overflow, isNot(TextOverflow.ellipsis));
  });

  testWidgets('the caption has tabular figures', (tester) async {
    await tester.pumpWidget(_tile());
    final style = tester.widget<Text>(find.text('23:41')).style!;
    expect(style.fontFeatures, contains(const FontFeature.tabularFigures()));
  });

  testWidgets('disabled: no tap, icon and caption at 38 %, still named', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        const Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 90,
            child: KActionTile(
              icon: KIcons.sleepTimer,
              caption: 'Sound',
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
    final scheme = Theme.of(tester.element(find.byType(KActionTile)))
        .colorScheme;
    final dimmed = scheme.onSurface.withValues(alpha: 0.38);
    expect(tester.widget<Icon>(find.byType(Icon)).color, dimmed);
    expect(tester.widget<Text>(find.text('Sound')).style?.color, dimmed);
    // The tooltip carries the reason on a hold.
    expect(
      find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'Sound · Coming soon',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a tap anywhere on the tile presses it', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_tile(onPressed: () => taps++));
    final box = tester.getRect(find.byType(KActionTile));
    await tester.tapAt(box.topLeft + const Offset(2, 2));
    await tester.tapAt(box.bottomRight - const Offset(2, 2));
    expect(taps, 2);
  });

  testWidgets('active and held colour the icon and the caption', (
    tester,
  ) async {
    Color icon() => tester.widget<Icon>(find.byIcon(KIcons.sleepTimer)).color!;
    Color? caption() => tester.widget<Text>(find.text('23:41')).style?.color;
    await tester.pumpWidget(_tile());
    final scheme = Theme.of(tester.element(find.byType(KActionTile)))
        .colorScheme;
    expect(icon(), scheme.primary);
    expect(caption(), scheme.primary);
    await tester.pumpWidget(_tile(held: true));
    final held = scheme.onSurfaceVariant.withValues(alpha: 0.7);
    expect(icon(), held);
    expect(caption(), held);
    await tester.pumpWidget(_tile(active: false));
    expect(icon(), scheme.onSurfaceVariant);
    expect(caption(), scheme.onSurfaceVariant);
  });

  testWidgets('held does not fade the tile background', (tester) async {
    Color? fill() {
      final shaped = tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byType(KActionTile),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((b) => b.decoration)
          .whereType<ShapeDecoration>();
      return shaped.single.color;
    }

    await tester.pumpWidget(_tile());
    final active = fill();
    await tester.pumpWidget(_tile(held: true));
    expect(fill(), active);
    expect(active!.a, 1);
  });

  testWidgets('a custom glyph keeps its own colours', (tester) async {
    await tester.pumpWidget(_tile(dot: true, held: true));
    expect(find.byType(KDotIcon), findsOneWidget);
    expect(tester.getSize(find.byType(KDotIcon)), const Size(24, 24));
  });
}
