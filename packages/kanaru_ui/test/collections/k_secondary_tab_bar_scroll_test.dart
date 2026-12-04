import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';
import 'k_secondary_tab_bar_support.dart';

void main() {
  testWidgets('the last of 20 tabs is scrolled fully into view', (
    tester,
  ) async {
    useWindow(tester, phoneSize);
    await tester.pumpWidget(host(const TabBarHost(20, start: 19)));
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.text('Tab 19'));
    expect(rect.right, lessThanOrEqualTo(phoneSize.width));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(tabScrollOffset(tester), greaterThan(0));
  });

  testWidgets('desktop: the last tab is is not under the back arrow', (
    tester,
  ) async {
    useWindow(tester, desktopSize);
    await tester.pumpWidget(host(const TabBarHost(20, start: 19)));
    await tester.pumpAndSettle();
    final tab = tester.getRect(find.text('Tab 19'));
    final back = tester.getRect(byIconButton('Previous tabs'));
    expect(back.overlaps(tab), isFalse);
  });

  testWidgets('focus stays on the selected tab when the count changes', (
    tester,
  ) async {
    useWindow(tester, phoneSize);
    var count = 5;
    late StateSetter set;
    await tester.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return tabBar(tabLabels(count), 2, (_) {});
          },
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    set(() => count = 6);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'secondary tab 2');
  });

  testWidgets('no arrows and no scroll without overflow', (tester) async {
    useWindow(tester, desktopSize);
    await tester.pumpWidget(host(tabBar(tabLabels(3), 0, (_) {})));
    expect(byIconButton('Next tabs'), findsNothing);
    expect(byIconButton('Previous tabs'), findsNothing);
  });

  testWidgets('desktop arrows appear only toward hidden tabs and scroll', (
    tester,
  ) async {
    useWindow(tester, desktopSize);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(tabBar(tabLabels(30), 0, (_) {})));
    await tester.pumpAndSettle();
    expect(byIconButton('Previous tabs'), findsNothing);
    expect(byIconButton('Next tabs'), findsOneWidget);
    expect(find.bySemanticsLabel('Scroll tabs forward'), findsOneWidget);
    await tester.tap(byIconButton('Next tabs'));
    await tester.pumpAndSettle();
    expect(tabScrollOffset(tester), greaterThan(0));
    expect(byIconButton('Previous tabs'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('mobile has no arrows although tabs overflow', (tester) async {
    useWindow(tester, phoneSize);
    await tester.pumpWidget(host(tabBar(tabLabels(30), 0, (_) {})));
    await tester.pumpAndSettle();
    expect(byIconButton('Next tabs'), findsNothing);
    expect(tabScrollOffset(tester), 0);
  });

  testWidgets('arrows follow a resize', (tester) async {
    useWindow(tester, desktopSize);
    await tester.pumpWidget(host(tabBar(tabLabels(8), 0, (_) {})));
    await tester.pumpAndSettle();
    expect(byIconButton('Next tabs'), findsNothing);
    useWindow(tester, const Size(1200, 800));
    await tester.pumpWidget(host(tabBar(tabLabels(30), 0, (_) {})));
    await tester.pumpAndSettle();
    expect(byIconButton('Next tabs'), findsOneWidget);
  });

  testWidgets('reduced motion jumps to the selected tab', (tester) async {
    useWindow(tester, phoneSize);
    await tester.pumpWidget(host(const TabBarHost(20), reduceMotion: true));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(find.text('Tab 19')).right, lessThanOrEqualTo(360));
  });

  testWidgets('leading slot sits before the tabs', (tester) async {
    useWindow(tester, phoneSize);
    await tester.pumpWidget(
      host(tabBar(tabLabels(2), 0, (_) {}, leading: const SizedBox(width: 40))),
    );
    expect(tester.getRect(find.text('Tab 0')).left, greaterThan(40));
  });

  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('no overflow ($name)', (tester) async {
      useWindow(tester, phoneSize);
      await tester.pumpWidget(
        host(
          tabBar(tabLabels(6), 2, (_) {}),
          brightness: brightness,
          textScale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no overflow at 200 % text', (tester) async {
    useWindow(tester, phoneSize);
    await tester.pumpWidget(
      host(tabBar(tabLabels(6), 2, (_) {}), textScale: 2),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
