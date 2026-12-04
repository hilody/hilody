import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

const _desktop = Size(1300, 800);
const _phone = Size(360, 800);

Widget _bar(
  List<String> labels,
  int selected,
  ValueChanged<int> onSelected, {
  Widget? leading,
}) => Align(
  alignment: Alignment.topCenter,
  child: KSecondaryTabBar(
    labels: labels,
    selectedIndex: selected,
    onSelected: onSelected,
    backTooltip: 'Previous tabs',
    backLabel: 'Scroll tabs back',
    forwardTooltip: 'Next tabs',
    forwardLabel: 'Scroll tabs forward',
    leading: leading,
  ),
);

List<String> _labels(int n) => [for (var i = 0; i < n; i++) 'Tab $i'];

/// Wraps a bar whose selection the test drives.
class _Host extends StatefulWidget {
  const _Host(this.count, {this.start = 0});
  final int count;
  final int start;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late int selected = widget.start;
  @override
  Widget build(BuildContext context) => _bar(
    _labels(widget.count),
    selected,
    (i) => setState(() => selected = i),
  );
}

double _scrollOffset(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;

void main() {
  testWidgets('exposes selection and mutually exclusive tabs', (tester) async {
    useWindow(tester, _phone);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_bar(_labels(3), 1, (_) {})));
    expect(bySelected('Tab 1'), findsOneWidget);
    expect(bySelected('Tab 0'), findsNothing);
    final node = tester.getSemantics(find.bySemanticsLabel('Tab 0'));
    expect(
      node,
      isSemantics(
        label: 'Tab 0',
        isButton: true,
        isSelected: false,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('tap selects a tab', (tester) async {
    useWindow(tester, _phone);
    final taps = <int>[];
    await tester.pumpWidget(host(_bar(_labels(3), 0, taps.add)));
    await tester.tap(find.text('Tab 2'));
    expect(taps, [2]);
  });

  testWidgets('arrow, Home and End keys select and move focus', (tester) async {
    useWindow(tester, _phone);
    await tester.pumpWidget(host(const _Host(4)));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(bySelected('Tab 1'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(bySelected('Tab 3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(bySelected('Tab 2'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(bySelected('Tab 0'), findsOneWidget);
  });

  testWidgets('only the selected tab is in the Tab order', (tester) async {
    useWindow(tester, _phone);
    await tester.pumpWidget(
      host(
        Column(
          children: [
            const TextField(key: ValueKey('before')),
            _bar(_labels(3), 1, (_) {}),
            const TextField(key: ValueKey('after')),
          ],
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('before')));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'secondary tab 1');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    final after = tester.state<EditableTextState>(
      find.descendant(
        of: find.byKey(const ValueKey('after')),
        matching: find.byType(EditableText),
      ),
    );
    expect(after.widget.focusNode.hasFocus, isTrue);
  });

  testWidgets('the last of 20 tabs is scrolled fully into view', (
    tester,
  ) async {
    useWindow(tester, _phone);
    await tester.pumpWidget(host(const _Host(20, start: 19)));
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.text('Tab 19'));
    expect(rect.right, lessThanOrEqualTo(_phone.width));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(_scrollOffset(tester), greaterThan(0));
  });

  testWidgets('desktop: the last tab is is not under the back arrow', (
    tester,
  ) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(const _Host(20, start: 19)));
    await tester.pumpAndSettle();
    final tab = tester.getRect(find.text('Tab 19'));
    final back = tester.getRect(byIconButton('Previous tabs'));
    expect(back.overlaps(tab), isFalse);
  });

  testWidgets('focus stays on the selected tab when the count changes', (
    tester,
  ) async {
    useWindow(tester, _phone);
    var count = 5;
    late StateSetter set;
    await tester.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return _bar(_labels(count), 2, (_) {});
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
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_bar(_labels(3), 0, (_) {})));
    expect(byIconButton('Next tabs'), findsNothing);
    expect(byIconButton('Previous tabs'), findsNothing);
  });

  testWidgets('desktop arrows appear only toward hidden tabs and scroll', (
    tester,
  ) async {
    useWindow(tester, _desktop);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_bar(_labels(30), 0, (_) {})));
    await tester.pumpAndSettle();
    expect(byIconButton('Previous tabs'), findsNothing);
    expect(byIconButton('Next tabs'), findsOneWidget);
    expect(find.bySemanticsLabel('Scroll tabs forward'), findsOneWidget);
    await tester.tap(byIconButton('Next tabs'));
    await tester.pumpAndSettle();
    expect(_scrollOffset(tester), greaterThan(0));
    expect(byIconButton('Previous tabs'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('mobile has no arrows although tabs overflow', (tester) async {
    useWindow(tester, _phone);
    await tester.pumpWidget(host(_bar(_labels(30), 0, (_) {})));
    await tester.pumpAndSettle();
    expect(byIconButton('Next tabs'), findsNothing);
    expect(_scrollOffset(tester), 0);
  });

  testWidgets('arrows follow a resize', (tester) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_bar(_labels(8), 0, (_) {})));
    await tester.pumpAndSettle();
    expect(byIconButton('Next tabs'), findsNothing);
    useWindow(tester, const Size(1200, 800));
    await tester.pumpWidget(host(_bar(_labels(30), 0, (_) {})));
    await tester.pumpAndSettle();
    expect(byIconButton('Next tabs'), findsOneWidget);
  });

  testWidgets('reduced motion jumps to the selected tab', (tester) async {
    useWindow(tester, _phone);
    await tester.pumpWidget(host(const _Host(20), reduceMotion: true));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(find.text('Tab 19')).right, lessThanOrEqualTo(360));
  });

  testWidgets('leading slot sits before the tabs', (tester) async {
    useWindow(tester, _phone);
    await tester.pumpWidget(
      host(_bar(_labels(2), 0, (_) {}, leading: const SizedBox(width: 40))),
    );
    expect(tester.getRect(find.text('Tab 0')).left, greaterThan(40));
  });

  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('no overflow ($name)', (tester) async {
      useWindow(tester, _phone);
      await tester.pumpWidget(
        host(
          _bar(_labels(6), 2, (_) {}),
          brightness: brightness,
          textScale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no overflow at 200 % text', (tester) async {
    useWindow(tester, _phone);
    await tester.pumpWidget(host(_bar(_labels(6), 2, (_) {}), textScale: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
