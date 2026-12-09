import 'dart:ui' show FontFeature, PointerDeviceKind, Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

Widget _row({
  bool selected = false,
  bool enabled = true,
  bool expanded = true,
}) => host(
  Center(
    child: SizedBox(
      width: expanded ? 216 : 48,
      child: KNavRow(
        icon: Icons.home_outlined,
        selectedIcon: Icons.home,
        label: 'Trang chủ',
        selected: selected,
        expanded: expanded,
        onTap: enabled ? () {} : null,
      ),
    ),
  ),
);

Color? _tint(WidgetTester t) =>
    (t.widget<AnimatedContainer>(find.byType(AnimatedContainer)).decoration!
            as BoxDecoration)
        .color;

void main() {
  testWidgets('selected: 48 dp row, 3 dp primary bar, tint 14 %', (t) async {
    await t.pumpWidget(_row(selected: true));
    final scheme = Theme.of(t.element(find.byType(KNavRow))).colorScheme;
    expect(t.getSize(find.byType(KNavRow)).height, 48);
    final bar = find.byKey(const ValueKey('nav-row-bar'));
    expect(t.getSize(bar), const Size(3, 48));
    expect(t.widget<ColoredBox>(bar).color, scheme.primary);
    final tint = _tint(t);
    expect(tint, scheme.primary.withValues(alpha: 0.14));
    expect(t.widget<Icon>(find.byType(Icon)).icon, Icons.home);
    expect(t.widget<Icon>(find.byType(Icon)).color, scheme.primary);
  });

  testWidgets('hover on selected raises tint to 20 %', (t) async {
    await t.pumpWidget(_row(selected: true));
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: t.getCenter(find.byType(KNavRow)));
    await t.pumpAndSettle();
    final scheme = Theme.of(t.element(find.byType(KNavRow))).colorScheme;
    expect(_tint(t), scheme.primary.withValues(alpha: 0.20));
  });

  testWidgets('unselected: no bar, outlined icon; rail hides label', (t) async {
    await t.pumpWidget(_row(expanded: false));
    expect(find.byKey(const ValueKey('nav-row-bar')), findsNothing);
    expect(find.text('Trang chủ'), findsNothing);
    expect(t.widget<Icon>(find.byType(Icon)).icon, Icons.home_outlined);
  });

  testWidgets('disabled never shows the selected style', (t) async {
    await t.pumpWidget(_row(selected: true, enabled: false));
    expect(find.byKey(const ValueKey('nav-row-bar')), findsNothing);
  });

  testWidgets('exposes button semantics: tap action, selected, enabled', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(_row(selected: true));
    final node = t.getSemantics(find.bySemanticsLabel('Trang chủ'));
    final data = node.getSemanticsData();
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.flagsCollection.isSelected, Tristate.isTrue);
    expect(data.flagsCollection.isEnabled, Tristate.isTrue);
    expect(data.hasAction(SemanticsAction.tap), isTrue);

    await t.pumpWidget(_row(enabled: false));
    final off = t.getSemantics(find.bySemanticsLabel('Trang chủ'));
    expect(off.getSemanticsData().flagsCollection.isEnabled, Tristate.isFalse);
    expect(off.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    handle.dispose();
  });

  testWidgets('no hover overlay is stacked on the tint', (t) async {
    await t.pumpWidget(_row(selected: true));
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: t.getCenter(find.byType(KNavRow)));
    await t.pumpAndSettle();
    final ink = t.widget<InkWell>(find.byType(InkWell));
    expect(
      ink.overlayColor!.resolve({WidgetState.hovered}),
      Colors.transparent,
    );
    expect(
      ink.overlayColor!.resolve({WidgetState.focused}),
      Colors.transparent,
    );
    expect(ink.overlayColor!.resolve({WidgetState.pressed}), isNull);
  });

  for (final selected in [false, true]) {
    testWidgets('icon and label are vertically centred (selected: $selected)', (
      t,
    ) async {
      await t.pumpWidget(_row(selected: selected));
      final row = t.getCenter(find.byType(KNavRow)).dy;
      expect(t.getCenter(find.byType(Icon)).dy, moreOrLessEquals(row));
      expect(
        t.getCenter(find.text('Trang chủ')).dy,
        moreOrLessEquals(row, epsilon: 1),
      );
    });
  }

  group('value and glyph', () {
    Widget valueRow({
      String? value,
      String label = 'Hẹn giờ ngủ',
      double scale = 1,
      bool active = false,
      bool held = false,
      bool enabled = true,
      bool expanded = true,
      Widget? glyph,
      FocusNode? focusNode,
    }) => host(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: expanded ? 216 : 72,
          child: KNavRow(
            icon: Icons.timer_outlined,
            selectedIcon: Icons.timer,
            label: label,
            selected: false,
            expanded: expanded,
            value: value,
            active: active,
            held: held,
            glyph: glyph,
            focusNode: focusNode,
            onTap: enabled ? () {} : null,
          ),
        ),
      ),
      textScale: scale,
    );

    for (final scale in [1.0, 1.3, 2.0]) {
      for (final value in ['23:41', 'Hàng đợi', '1:23:45']) {
        testWidgets('216 dp, text $scale, "$value": fits -> same line, else '
            'below; inside the row, never over the label', (t) async {
          await t.pumpWidget(valueRow(value: value, scale: scale));
          expect(t.takeException(), isNull);
          final row = t.getRect(find.byType(KNavRow));
          final label = t.getRect(find.text('Hẹn giờ ngủ'));
          final val = t.getRect(find.text(value));
          expect(row.height, greaterThanOrEqualTo(48));
          expect(row.contains(val.topLeft), isTrue);
          expect(row.contains(val.bottomRight), isTrue);
          // 12 dp from the right edge at most flush with it.
          expect(val.right, lessThanOrEqualTo(row.right - 12 + 0.5));
          expect(label.overlaps(val), isFalse);
          // Label text widths at the row's slot: 216 - 12 - 24 - 12 - 12.
          const slot = 216 - 12 - 24 - 12 - 12;
          final fits = label.width + val.width <= slot + 0.5;
          if (val.top >= label.bottom - 0.5) {
            // Below: it did not fit on one line (when the label did not wrap).
            expect(val.left, moreOrLessEquals(label.left));
          } else {
            expect(fits, isTrue);
            expect(val.right, moreOrLessEquals(row.right - 12));
            expect(label.left, moreOrLessEquals(row.left + 12 + 24 + 12));
          }
        });
      }
    }

    testWidgets('boundary: label + value fit but label + 8 dp gap + value do '
        'not -> value goes below; on one line the gap is at least 8', (
      t,
    ) async {
      Widget at(double w) => host(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: w,
            child: KNavRow(
              icon: Icons.timer_outlined,
              selectedIcon: Icons.timer,
              label: 'Ab',
              value: '1:23',
              selected: false,
              onTap: () {},
            ),
          ),
        ),
      );
      await t.pumpWidget(at(400));
      final labelW = t.getSize(find.text('Ab')).width;
      final valueW = t.getSize(find.text('1:23')).width;
      // Row chrome: 12 + 24 + 12 before the text, 12 after the value.
      final chrome = 12 + 24 + 12 + 12;
      for (final extra in [0.0, 2.0, 4.0, 7.0, 8.0, 9.0, 20.0]) {
        await t.pumpWidget(at(chrome + labelW + valueW + extra));
        final label = t.getRect(find.text('Ab'));
        final val = t.getRect(find.text('1:23'));
        final sameLine = val.top < label.bottom - 0.5;
        if (extra < 8) {
          expect(sameLine, isFalse, reason: 'extra $extra');
        } else {
          expect(sameLine, isTrue, reason: 'extra $extra');
          expect(val.left - label.right, greaterThanOrEqualTo(8 - 0.01));
        }
      }
    });

    testWidgets('a short label with a short value: label at the start, value '
        'at the end, one line', (t) async {
      await t.pumpWidget(valueRow(value: '1:23', label: 'Ab'));
      final row = t.getRect(find.byType(KNavRow));
      final label = t.getRect(find.text('Ab'));
      final val = t.getRect(find.text('1:23'));
      expect(label.left, moreOrLessEquals(row.left + 48));
      expect(val.right, moreOrLessEquals(row.right - 12));
      expect(val.center.dy, moreOrLessEquals(label.center.dy, epsilon: 2));
    });

    testWidgets('a single-line label without a value sits at the start', (
      t,
    ) async {
      await t.pumpWidget(valueRow(label: 'Ab'));
      final row = t.getRect(find.byType(KNavRow));
      expect(t.getRect(find.text('Ab')).left, moreOrLessEquals(row.left + 48));
      expect(row.height, 48);
    });

    testWidgets('row grows with text and stays tappable over its full area', (
      t,
    ) async {
      var taps = 0;
      await t.pumpWidget(
        host(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 216,
              child: KNavRow(
                icon: Icons.timer_outlined,
                selectedIcon: Icons.timer,
                label: 'Hẹn giờ ngủ',
                value: '1:23:45',
                selected: false,
                onTap: () => taps++,
              ),
            ),
          ),
          textScale: 2,
        ),
      );
      final row = t.getRect(find.byType(KNavRow));
      expect(row.height, greaterThan(48));
      await t.tapAt(row.topLeft + const Offset(1, 1));
      await t.tapAt(row.bottomRight - const Offset(1, 1));
      await t.tapAt(row.topRight + const Offset(-1, 1));
      expect(taps, 3);
    });

    testWidgets('selection bar covers the full height of a tall row', (
      t,
    ) async {
      await t.pumpWidget(
        host(
          SizedBox(
            width: 216,
            child: KNavRow(
              icon: Icons.timer_outlined,
              selectedIcon: Icons.timer,
              label: 'Hẹn giờ ngủ',
              value: '1:23:45',
              selected: true,
              onTap: () {},
            ),
          ),
          textScale: 2,
        ),
      );
      expect(
        t.getSize(find.byKey(const ValueKey('nav-row-bar'))).height,
        t.getSize(find.byType(KNavRow)).height,
      );
    });

    testWidgets('value colours: default, active, held, disabled', (t) async {
      Color? colour(String v) => t.widget<Text>(find.text(v)).style?.color;
      await t.pumpWidget(valueRow(value: '23:41'));
      final scheme = Theme.of(t.element(find.byType(KNavRow))).colorScheme;
      expect(colour('23:41'), scheme.onSurfaceVariant);
      await t.pumpWidget(valueRow(value: '23:41', active: true));
      expect(colour('23:41'), scheme.primary);
      await t.pumpWidget(valueRow(value: '23:41', active: true, held: true));
      expect(colour('23:41'), scheme.onSurfaceVariant.withValues(alpha: 0.70));
      await t.pumpWidget(
        valueRow(value: '23:41', active: true, enabled: false),
      );
      expect(colour('23:41'), scheme.onSurface.withValues(alpha: 0.38));
    });

    testWidgets('value uses tabular figures', (t) async {
      await t.pumpWidget(valueRow(value: '23:41'));
      final style = t.widget<Text>(find.text('23:41')).style!;
      expect(style.fontFeatures, contains(const FontFeature.tabularFigures()));
    });

    testWidgets('glyph replaces the icon in a 24 dp slot and is not clipped', (
      t,
    ) async {
      await t.pumpWidget(
        valueRow(
          glyph: const KDotIcon(icon: Icons.timer),
          value: '23:41',
        ),
      );
      expect(find.byType(KDotIcon), findsOneWidget);
      final slot = t.getRect(
        find
            .ancestor(
              of: find.byType(KDotIcon),
              matching: find.byType(SizedBox),
            )
            .first,
      );
      expect(slot.size, const Size(24, 24));
      final dot = t.getRect(find.byKey(KDotIcon.dotKey));
      expect(dot.right, greaterThan(slot.right));
      // Nothing on the way clips the hanging dot.
      expect(
        find.ancestor(
          of: find.byType(KDotIcon),
          matching: find.byType(ClipRRect),
        ),
        findsOneWidget, // only the row's own rounded clip, around the whole row
      );
      final clip = t.getRect(find.byType(ClipRRect));
      expect(clip.contains(dot.topRight), isTrue);
    });

    testWidgets('focusNode receives focus', (t) async {
      final node = FocusNode();
      addTearDown(node.dispose);
      await t.pumpWidget(valueRow(value: '23:41', focusNode: node));
      node.requestFocus();
      await t.pump();
      expect(node.hasPrimaryFocus, isTrue);
    });

    testWidgets('spoken name includes the value; semanticLabel wins', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      await t.pumpWidget(valueRow(value: '23:41'));
      expect(find.bySemanticsLabel('Hẹn giờ ngủ, 23:41'), findsOneWidget);
      await t.pumpWidget(valueRow());
      expect(find.bySemanticsLabel('Hẹn giờ ngủ'), findsOneWidget);
      await t.pumpWidget(
        host(
          KNavRow(
            icon: Icons.timer_outlined,
            selectedIcon: Icons.timer,
            label: 'Hẹn giờ ngủ',
            value: '23:41',
            semanticLabel: 'còn 24 phút',
            selected: false,
            onTap: () {},
          ),
        ),
      );
      expect(find.bySemanticsLabel('còn 24 phút'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('rail: icon or glyph only, no label, no value', (t) async {
      await t.pumpWidget(valueRow(value: '23:41', expanded: false));
      expect(find.text('23:41'), findsNothing);
      expect(find.text('Hẹn giờ ngủ'), findsNothing);
      await t.pumpWidget(
        valueRow(
          value: '23:41',
          expanded: false,
          glyph: const KDotIcon(icon: Icons.timer),
        ),
      );
      expect(find.text('23:41'), findsNothing);
      expect(find.byType(KDotIcon), findsOneWidget);
      expect(t.getSize(find.byType(KNavRow)).height, 48);
    });

    testWidgets('disabled: dimmed label, no tap', (t) async {
      await t.pumpWidget(valueRow(value: '23:41', enabled: false));
      final scheme = Theme.of(t.element(find.byType(KNavRow))).colorScheme;
      expect(
        t.widget<Text>(find.text('Hẹn giờ ngủ')).style?.color,
        scheme.onSurface.withValues(alpha: 0.38),
      );
      expect(t.widget<InkWell>(find.byType(InkWell)).onTap, isNull);
    });
  });
}
