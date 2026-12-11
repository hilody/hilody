import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../support/host.dart';
import '../support/scaled_host.dart';

/// Row height of the test lists.
const fastRow = 64.0;

/// Groups of [per] rows: `G0`, `G1`, ...
KFastScrollSections groupsOf(int rows, {int per = 40, bool alphabet = false}) {
  final out = <KFastScrollSection>[];
  for (var at = 0, g = 0; at < rows; at += per, g++) {
    out.add(
      KFastScrollSection(
        label: 'G$g',
        firstIndex: at,
        count: at + per > rows ? rows - at : per,
      ),
    );
  }
  return KFastScrollSections(sections: out, alphabet: alphabet);
}

const fastTexts = KFastScrollSheetTexts(
  title: 'Jump to',
  subtitle: 'Sorted by title',
  countLabel: _songs,
);

String _songs(int n) => '$n songs';

/// A scroller over a fixed-extent list of [rows] rows; a tap on a row adds its
/// index to [taps].
Widget fastPage({
  required ScrollController scroll,
  required KFastScrollTargetController target,
  KFastScrollSections? sections,
  int rows = 1000,
  bool sheet = true,
  bool enabled = true,
  int minScreens = 3,
  List<int>? taps,
  Future<int?> Function(String)? onTypeAhead,
  String Function(String, bool)? typeAheadTip,
  Set<String> typeAheadIgnored = const {},
  bool rowFocus = false,
}) => KFastScroller(
  controller: scroll,
  targets: [target],
  sections: sections,
  semanticLabel: 'Fast scroll',
  jumpSheet: sheet ? fastTexts : null,
  enabled: enabled,
  minScreens: minScreens,
  onTypeAhead: onTypeAhead,
  typeAheadTip: typeAheadTip,
  typeAheadIgnored: typeAheadIgnored,
  child: CustomScrollView(
    controller: scroll,
    slivers: [
      KFastScrollTarget(
        controller: target,
        itemCount: rows,
        itemExtent: fastRow,
        sliver: SliverFixedExtentList(
          itemExtent: fastRow,
          delegate: SliverChildBuilderDelegate(
            (context, i) => _row(i, taps, rowFocus),
            childCount: rows,
          ),
        ),
      ),
    ],
  ),
);

const fastWindow = Size(400, 800);

/// Pumps a page with a scroller, scrolled so the thumb shows.
Future<
  ({
    ScrollController scroll,
    KFastScrollTargetController target,
    List<int> taps,
  })
>
openFast(
  WidgetTester tester, {
  KFastScrollSections? sections,
  int rows = 1000,
  bool sheet = true,
  bool scrolled = true,
  Widget Function(Widget)? wrap,
  bool reduceMotion = false,
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  useWindow(tester, fastWindow);
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  final target = KFastScrollTargetController();
  final taps = <int>[];
  final page = fastPage(
    scroll: scroll,
    target: target,
    sections: sections,
    rows: rows,
    sheet: sheet,
    taps: taps,
  );
  await tester.pumpWidget(
    scaledHost(
      wrap == null ? page : wrap(page),
      reduceMotion: reduceMotion,
      textScale: textScale,
      brightness: brightness,
    ),
  );
  if (scrolled) {
    scroll.jumpTo(5000);
    await tester.pump();
  }
  return (scroll: scroll, target: target, taps: taps);
}

/// Runs out the pending hide timer so the test ends clean.
Future<void> settleFast(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

/// Asks the semantics node under [finder] to do [action], as a screen reader
/// would.
void performSemantics(
  WidgetTester tester,
  Finder finder,
  SemanticsAction action,
) {
  final node = tester.getSemantics(finder);
  node.owner!.performAction(node.id, action);
}

Widget _row(int i, List<int>? taps, bool rowFocus) {
  final row = GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => taps?.add(i),
    child: Align(alignment: Alignment.centerLeft, child: Text('row $i')),
  );
  if (!rowFocus) return row;
  return KFastScrollRowFocus(
    index: i,
    // A focusable inside the row, like the heart of a song row: a jump must
    // land on the row, not on this.
    child: Focus(
      debugLabel: 'row $i',
      child: Stack(
        children: [
          row,
          Focus(debugLabel: 'button $i', child: const SizedBox()),
        ],
      ),
    ),
  );
}

const desktopWindow = Size(1300, 800);

/// Pumps a scroller on the desktop shell (wide window).
Future<
  ({
    ScrollController scroll,
    KFastScrollTargetController target,
    List<int> taps,
  })
>
openDesktop(
  WidgetTester tester, {
  int rows = 1000,
  KFastScrollSections? sections,
  Future<int?> Function(String)? onTypeAhead,
  Set<String> typeAheadIgnored = const {'m', '[', ']'},
  bool rowFocus = false,
  Widget Function(Widget)? wrap,
  double textScale = 1,
  bool reduceMotion = false,
}) async {
  useWindow(tester, desktopWindow);
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  final target = KFastScrollTargetController();
  final taps = <int>[];
  final page = fastPage(
    scroll: scroll,
    target: target,
    sections: sections,
    rows: rows,
    taps: taps,
    onTypeAhead: onTypeAhead,
    typeAheadTip: (p, found) => found ? 'Jump to: $p' : 'None for: $p',
    typeAheadIgnored: typeAheadIgnored,
    rowFocus: rowFocus,
  );
  await tester.pumpWidget(
    scaledHost(
      wrap == null ? page : wrap(page),
      textScale: textScale,
      reduceMotion: reduceMotion,
    ),
  );
  await tester.pump();
  return (scroll: scroll, target: target, taps: taps);
}

/// A list at offset 5000 whose scroller can be switched on and off.
Future<({ScrollController scroll, ValueNotifier<bool> enabled})> openToggle(
  WidgetTester tester, {
  required Size window,
}) async {
  useWindow(tester, window);
  final scroll = ScrollController();
  final enabled = ValueNotifier(true);
  final target = KFastScrollTargetController();
  addTearDown(() {
    scroll.dispose();
    enabled.dispose();
  });
  await tester.pumpWidget(
    scaledHost(
      ValueListenableBuilder(
        valueListenable: enabled,
        builder: (context, on, _) => fastPage(
          scroll: scroll,
          target: target,
          sections: groupsOf(1000),
          enabled: on,
        ),
      ),
    ),
  );
  scroll.jumpTo(5000);
  await tester.pump();
  return (scroll: scroll, enabled: enabled);
}
