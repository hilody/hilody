import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

const desktopSize = Size(1300, 800);
const phoneSize = Size(360, 800);

Widget tabBar(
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

List<String> tabLabels(int n) => [for (var i = 0; i < n; i++) 'Tab $i'];

/// Wraps a bar whose selection the test drives.
class TabBarHost extends StatefulWidget {
  const TabBarHost(this.count, {super.key, this.start = 0});
  final int count;
  final int start;
  @override
  State<TabBarHost> createState() => _TabBarHostState();
}

class _TabBarHostState extends State<TabBarHost> {
  late int selected = widget.start;
  @override
  Widget build(BuildContext context) => tabBar(
    tabLabels(widget.count),
    selected,
    (i) => setState(() => selected = i),
  );
}

double tabScrollOffset(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;
