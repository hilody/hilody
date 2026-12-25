import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import 'k_secondary_tab_bar_support.dart';

/// Holds the selection the way a tab page does.
class _Tabs {
  int selected = 0;
  final reported = <int>[];
  final position = ValueNotifier<double>(0);
  late StateSetter _set;

  void select(int i) => _set(() => selected = i);

  Widget build({bool reduceMotion = false}) => host(
    StatefulBuilder(
      builder: (_, set) {
        _set = set;
        return Column(
          children: [
            // Stands for the tab bar's underline: it repaints on every write.
            ValueListenableBuilder<double>(
              valueListenable: position,
              builder: (_, value, _) => Text('at $value'),
            ),
            Expanded(
              child: KTabPager(
                tabCount: 3,
                selectedIndex: selected,
                position: position,
                onSettled: (i) {
                  reported.add(i);
                  select(i);
                },
                itemBuilder: (_, i) => Center(child: Text('page $i')),
              ),
            ),
          ],
        );
      },
    ),
    reduceMotion: reduceMotion,
  );
}

void main() {
  testWidgets('choosing back while a move runs returns to that tab', (
    tester,
  ) async {
    useWindow(tester, phoneSize);
    final tabs = _Tabs();
    await tester.pumpWidget(tabs.build());
    tabs.select(2);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // Back again while page 0 is still the nearest one.
    tabs.select(0);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('page 0'), findsOneWidget);
    expect(tabs.selected, 0);
  });

  testWidgets('a swipe that rests on another page reports it once', (
    tester,
  ) async {
    useWindow(tester, phoneSize);
    final tabs = _Tabs();
    await tester.pumpWidget(tabs.build());
    await tester.fling(find.byType(KTabPager), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(tabs.reported, [1]);
    expect(find.text('page 1'), findsOneWidget);
  });

  testWidgets('passing pages are not reported during a tap move', (
    tester,
  ) async {
    useWindow(tester, phoneSize);
    final tabs = _Tabs();
    await tester.pumpWidget(tabs.build());
    tabs.select(2);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // A finger landing on the moving pages ends the scroll between two tabs.
    final touch = await tester.startGesture(
      tester.getCenter(find.byType(KTabPager)),
    );
    expect(tabs.reported, isEmpty);
    await touch.up();
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion jumps without an exception', (tester) async {
    useWindow(tester, phoneSize);
    final tabs = _Tabs();
    await tester.pumpWidget(tabs.build(reduceMotion: true));
    tabs.select(2);
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('page 2'), findsOneWidget);
    expect(find.text('at 2.0'), findsOneWidget);
    expect(tabs.reported, isEmpty);
  });

  testWidgets('desktop does not swipe', (tester) async {
    useWindow(tester, desktopSize);
    final tabs = _Tabs();
    await tester.pumpWidget(tabs.build());
    await tester.fling(find.byType(KTabPager), const Offset(-600, 0), 1000);
    await tester.pumpAndSettle();
    expect(tabs.reported, isEmpty);
    expect(find.text('page 0'), findsOneWidget);
  });
}
