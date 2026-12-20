import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/collections/k_menu_panel.dart';
import 'package:hilody_ui/src/widgets/collections/k_menu_row.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/scaled_host.dart';

const _leaf = KMenuPage(
  title: 'Last',
  groups: [
    [KMenuRow(title: 'Leaf')],
  ],
);
const _sub = KMenuPage(
  title: 'Child',
  groups: [
    [KMenuRow(title: 'Next', opens: _leaf)],
  ],
);
const _root = KMenuPage(
  groups: [
    [
      KMenuRow(title: 'More', opens: _sub),
      KMenuRow(title: 'Two'),
      KMenuRow(title: 'Three'),
      KMenuRow(title: 'Four'),
    ],
  ],
);

Future<void> _open(
  WidgetTester t, {
  KMenuPage page = _root,
  bool desktop = false,
  bool reduce = false,
}) async {
  useWindow(t, Size(desktop ? 1300 : 400, 800));
  await t.pumpWidget(
    scaledHost(
      Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              showKLayeredMenu(context, root: page, viaKeyboard: desktop),
          child: const Text('open'),
        ),
      ),
      reduceMotion: reduce,
    ),
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'sheet keeps the taller parent, blocks it, and retreats one level',
    (t) async {
      await _open(t);
      final sheet = find.byType(BottomSheet);
      final before = t.getRect(sheet);
      final point = t.getCenter(find.text('More'));
      await t.tapAt(point);
      await t.pump();
      final start = t.getTopLeft(find.text('Child')).dy;
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.text('Child')).dy, lessThan(start));
      expect(t.getRect(sheet), before);
      expect(find.text('More'), findsOneWidget);
      expect(find.text('More').hitTestable(), findsNothing);
      expect(
        find.semantics.byPredicate(
          (node) => node.getSemanticsData().label == 'More',
        ),
        findsNothing,
      );
      final scheme = Theme.of(t.element(sheet)).colorScheme;
      expect(
        find.descendant(
          of: sheet,
          matching: find.byWidgetPredicate(
            (w) =>
                w is ColoredBox &&
                w.color == scheme.scrim.withValues(alpha: .32),
          ),
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Next'));
      await t.pumpAndSettle();
      expect(t.getRect(sheet), before);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Last'), findsNothing);
      expect(find.text('Next').hitTestable(), findsOneWidget);
      await t.tapAt(point);
      await t.pumpAndSettle();
      expect(find.text('Child'), findsNothing);
      expect(find.text('More').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'a taller child grows the sheet immediately with reduced motion',
    (t) async {
      await _open(
        t,
        reduce: true,
        page: const KMenuPage(
          groups: [
            [KMenuRow(title: 'Small', opens: _root)],
          ],
        ),
      );
      final sheet = find.byType(BottomSheet);
      final height = t.getSize(sheet).height;
      await t.tap(find.text('Small'));
      await t.pump();
      expect(t.getSize(sheet).height, greaterThan(height));
      expect(find.text('Four').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    '11-R05 popping disposes only the child controller before closing',
    (t) async {
      await _open(t);
      ScrollController controller() =>
          t.widget<ListView>(find.byType(ListView).last).controller!;
      final root = controller();
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      final child = controller();
      await t.tap(find.text('Child'));
      await t.pumpAndSettle();
      expect(controller(), same(root));
      expect(root.hasClients, isTrue);
      expect(() => child.addListener(() {}), throwsFlutterError);
    },
  );

  testWidgets(
    'desktop opens right, then left near edge, arrows and Esc restore focus',
    (t) async {
      await _open(t, desktop: true);
      Rect panel() => t.getRect(find.byType(KMenuPanel).last);
      String? focused() => FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<KMenuRowTile>()
          ?.row
          .title;
      Future<void> key(LogicalKeyboardKey key) async {
        await t.sendKeyEvent(key);
        await t.pumpAndSettle();
      }

      final root = panel();
      final row = find.widgetWithText(KMenuRowTile, 'More');
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: t.getCenter(row));
      addTearDown(mouse.removePointer);
      await t.pumpAndSettle();
      expect(find.text('Child'), findsNothing);
      await key(LogicalKeyboardKey.arrowRight);
      final right = panel();
      expect(right.width, 300);
      expect(right.left, root.right + 8);
      expect(right.top, t.getTopLeft(row).dy);
      final tint = Theme.of(t.element(row)).colorScheme.secondaryContainer;
      expect(
        find.descendant(
          of: row,
          matching: find.byWidgetPredicate(
            (w) => w is Material && w.color == tint,
          ),
        ),
        findsOneWidget,
      );
      expect(focused(), 'Next');
      await key(LogicalKeyboardKey.enter);
      expect(panel().right, right.left - 8);
      expect(focused(), 'Leaf');
      await key(LogicalKeyboardKey.arrowLeft);
      expect(focused(), 'Next');
      await key(LogicalKeyboardKey.escape);
      expect(focused(), 'More');
      await key(LogicalKeyboardKey.escape);
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets('desktop lifts a long submenu at the bottom edge', (t) async {
    await _open(
      t,
      desktop: true,
      page: KMenuPage(
        groups: [
          [
            KMenuRow(
              title: 'More',
              opens: KMenuPage(
                title: 'Long',
                groups: [
                  [for (var i = 0; i < 25; i++) KMenuRow(title: 'Item $i')],
                ],
              ),
            ),
          ],
        ],
      ),
    );
    await t.tap(find.text('More'));
    await t.pumpAndSettle();
    final child = t.getRect(find.byType(KMenuPanel).last);
    expect(child.bottom, 800);
    expect(child.top, lessThan(t.getTopLeft(find.text('More')).dy));
    await t.tap(find.text('Long'));
    await t.pumpAndSettle();
    expect(find.text('Item 0'), findsNothing);
  });

  for (final chip in [true, false]) {
    testWidgets(
      '11-05 secondary ${chip ? "chip" : "button"} wins over navigation',
      (t) async {
        final calls = <String>[];
        await _open(
          t,
          page: KMenuPage(
            groups: [
              [
                KMenuRow(
                  title: 'More',
                  opens: _sub,
                  chips: [
                    KMenuChip(label: 'Chip', onTap: () => calls.add('chip')),
                  ],
                  trailing: KMenuTrailing(
                    icon: KIcons.openInNew,
                    tooltip: 'Reveal',
                    onPressed: () => calls.add('button'),
                  ),
                ),
              ],
            ],
          ),
        );
        await t.tap(chip ? find.text('Chip') : find.byIcon(KIcons.openInNew));
        await t.pumpAndSettle();
        expect(calls, [chip ? 'chip' : 'button']);
        expect(find.byType(BottomSheet), findsNothing);
      },
    );
  }
}
