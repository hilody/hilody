import 'package:flutter/animation.dart' show Cubic;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

/// The dropdown-panel forms of the shared widgets: sizes only; the default
/// looks stay covered by their own tests.
void main() {
  Widget inPanel(Widget child) => host(
    Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 320,
        child: KRowEdgesScope(edges: KRowEdges.inset, child: child),
      ),
    ),
  );

  group('KListRow dense', () {
    testWidgets('is 40 tall, inset 8, with 20 dp icons', (tester) async {
      await tester.pumpWidget(
        inPanel(
          KListRow(
            dense: true,
            leading: const Icon(KIcons.replayGain),
            title: const Text('ReplayGain'),
            trailing: const Icon(KIcons.chevronRight),
            onTap: () {},
          ),
        ),
      );
      final row = tester.getRect(find.byType(KListRow));
      expect(row.height, KLayout.dropdownRowHeight);
      final title = tester.getRect(find.text('ReplayGain'));
      expect(title.left, greaterThan(row.left + KSpace.x2 + KSpace.x3));
      for (final icon in tester.widgetList<Icon>(find.byType(Icon))) {
        expect(IconTheme.of(tester.element(find.byWidget(icon))).size, 20);
      }
    });

    testWidgets('has no fill of its own until it is selected', (tester) async {
      Future<int> fills({required bool selected}) async {
        await tester.pumpWidget(
          inPanel(
            KListRow(
              dense: true,
              selected: selected,
              title: const Text('Row'),
              onTap: () {},
            ),
          ),
        );
        final scheme = Theme.of(tester.element(find.byType(KListRow)))
            .colorScheme;
        return tester
            .widgetList<DecoratedBox>(
              find.descendant(
                of: find.byType(KListRow),
                matching: find.byType(DecoratedBox),
              ),
            )
            .where(
              (b) =>
                  b.decoration is ShapeDecoration &&
                  (b.decoration as ShapeDecoration).color ==
                      scheme.secondaryContainer,
            )
            .length;
      }

      expect(await fills(selected: false), 0);
      expect(await fills(selected: true), 1);
    });

    testWidgets('selected and tap are told through semantics', (tester) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(
        inPanel(
          KListRow(
            dense: true,
            selected: true,
            title: const Text('Row'),
            onTap: () => taps++,
          ),
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Row')),
        isSemantics(
          isButton: true,
          isSelected: true,
          isEnabled: true,
          hasTapAction: true,
          label: 'Row',
          hasSelectedState: true,
          hasEnabledState: true,
        ),
      );
      await tester.tapAt(
        tester.getTopLeft(find.byType(KListRow)) + const Offset(60, 1),
      );
      expect(taps, 1, reason: 'the band above the tint still takes taps');
      semantics.dispose();
    });

    testWidgets('the default row keeps its 48 dp look', (tester) async {
      await tester.pumpWidget(
        inPanel(KListRow(title: const Text('Row'), onTap: () {})),
      );
      expect(tester.getRect(find.byType(KListRow)).height, KLayout.minTarget);
    });
  });

  group('KChip dense', () {
    testWidgets('is 28 tall with 12 dp side padding', (tester) async {
      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.topLeft,
            child: KChip(dense: true, label: const Text('1,25'), onTap: () {}),
          ),
        ),
      );
      final chip = tester.getRect(find.byType(KChip));
      final label = tester.getRect(find.text('1,25'));
      expect(chip.height, 28);
      expect(label.left - chip.left, 12);
      expect(chip.right - label.right, 12);
    });

    testWidgets('a normal chip is untouched', (tester) async {
      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.topLeft,
            child: KChip(label: const Text('1,25'), onTap: () {}),
          ),
        ),
      );
      final chip = tester.getRect(find.byType(KChip));
      final label = tester.getRect(find.text('1,25'));
      expect(chip.height, greaterThan(28));
      expect(label.left - chip.left, 16);
    });
  });

  group('KSlider dense', () {
    Widget slider({KSliderDensity density = KSliderDensity.dense}) => host(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 200,
          child: KSlider(
            value: 0.5,
            density: density,
            drag: KSliderDrag.exclusive,
            onChanged: (_) {},
          ),
        ),
      ),
    );

    testWidgets('its box is 24 tall (regular stays 48)', (tester) async {
      await tester.pumpWidget(slider());
      expect(tester.getSize(find.byType(KSlider)).height, 24);
      await tester.pumpWidget(slider(density: KSliderDensity.regular));
      expect(tester.getSize(find.byType(KSlider)).height, 48);
    });

    testWidgets('autofocus by keyboard shows the ring, by mouse does not', (
      tester,
    ) async {
      // A key has to have been used for the ring to show at all.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      bool ring() => tester
          .widgetList<KFocusRing>(find.byType(KFocusRing))
          .any((r) => r.visible);
      Widget autofocused({required bool byKey}) => host(
        KSlider(
          value: 0.5,
          autofocus: true,
          autofocusViaKeyboard: byKey,
          onChanged: (_) {},
        ),
      );
      await tester.pumpWidget(autofocused(byKey: true));
      await tester.pump();
      expect(ring(), isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(autofocused(byKey: false));
      await tester.pump();
      expect(ring(), isFalse);
    });
  });

  test('emphasized-decelerate is the Material curve', () {
    expect(KMotion.emphasizedDecelerate, const Cubic(0.05, 0.7, 0.1, 1));
    expect(KMotion.emphasizedDecelerate.transform(0.5), greaterThan(0.8));
  });
}
