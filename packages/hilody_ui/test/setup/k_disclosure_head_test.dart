import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

Widget _head({bool open = false, VoidCallback? onTap, VoidCallback? onReset}) =>
    KDisclosureHead(
      icon: KIcons.customise,
      label: 'Tuỳ chỉnh',
      detail: 'Neon',
      semanticLabel: 'Tuỳ chỉnh Neon',
      open: open,
      onTap: onTap,
      action: onReset == null
          ? null
          : KIconButton(
              icon: KIcons.reset,
              tooltip: 'Đặt lại',
              onPressed: onReset,
            ),
    );

void main() {
  testWidgets('one button that says whether the block is open, worked by tap '
      'and by the keyboard', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(host(_head(onTap: () => taps++)));
    final closed = tester
        .getSemantics(find.byType(KDisclosureHead))
        .getSemanticsData();
    expect(closed.label, 'Tuỳ chỉnh Neon');
    expect(closed.flagsCollection.isButton, isTrue);
    expect(closed.flagsCollection.isExpanded, Tristate.isFalse);
    await tester.tap(find.byType(KDisclosureHead));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(taps, 2);
    await tester.pumpWidget(host(_head(open: true, onTap: () {})));
    expect(
      tester
          .getSemantics(find.byType(KDisclosureHead))
          .getSemanticsData()
          .flagsCollection
          .isExpanded,
      Tristate.isTrue,
    );
    handle.dispose();
  });

  testWidgets('the action is a button of its own left of the chevron', (
    tester,
  ) async {
    var toggled = 0;
    var reset = 0;
    await tester.pumpWidget(
      host(_head(onTap: () => toggled++, onReset: () => reset++)),
    );
    await tester.tap(byIconButton('Đặt lại'));
    expect((reset, toggled), (1, 0));
    expect(
      tester.getRect(byIconButton('Đặt lại')).right,
      lessThanOrEqualTo(tester.getRect(find.byIcon(KIcons.collapse)).left),
    );
  });

  testWidgets('without onTap it does nothing', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_head()));
    expect(
      tester
          .getSemantics(
            find.descendant(
              of: find.byType(KDisclosureHead),
              matching: find.byType(MergeSemantics),
            ),
          )
          .getSemanticsData()
          .flagsCollection
          .isEnabled,
      Tristate.isFalse,
    );
    handle.dispose();
  });

  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('fits 320 wide ($name)', (tester) async {
      useWindow(tester, const Size(320, 800));
      await tester.pumpWidget(
        host(
          _head(open: true, onTap: () {}, onReset: () {}),
          brightness: brightness,
          textScale: scale,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
