import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../support/finders.dart';
import 'fast_scroll_support.dart';

const _slider = 'Fast scroll';

/// Letters for part of the list; `#` first, `?` last when [withUnknown].
KFastScrollSections _letters({bool withUnknown = false}) => KFastScrollSections(
  alphabet: true,
  sections: [
    const KFastScrollSection(label: '#', firstIndex: 0, count: 250),
    const KFastScrollSection(label: 'A', firstIndex: 250, count: 250),
    const KFastScrollSection(label: 'C', firstIndex: 500, count: 250),
    KFastScrollSection(
      label: withUnknown ? '?' : 'D',
      firstIndex: 750,
      count: 250,
    ),
  ],
);

Finder _tile(String label, {required bool enabled}) => find.byWidgetPredicate(
  (w) =>
      w is Semantics &&
      w.properties.label == label &&
      w.properties.button == true &&
      w.properties.enabled == enabled,
  description: '${enabled ? 'enabled' : 'disabled'} tile "$label"',
);

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tapAt(tester.getCenter(byFastScrollSlider(_slider)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('letters: a 6 column grid, absent letters dimmed and dead', (
    tester,
  ) async {
    await openFast(tester, sections: _letters());
    await _openSheet(tester);
    expect(find.text('Jump to'), findsOneWidget);
    expect(find.text('Sorted by title'), findsOneWidget);
    for (final present in ['#', 'A', 'C', 'D']) {
      expect(_tile(present, enabled: true), findsOneWidget);
    }
    for (final absent in ['B', 'E', 'Z']) {
      expect(_tile(absent, enabled: false), findsOneWidget);
    }
    expect(find.text('?'), findsNothing, reason: 'no unknown group');
    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(y('E'), y('#'), reason: 'six per row: # A B C D E');
    expect(y('F'), greaterThan(y('E')), reason: 'then F starts the next row');
  });

  testWidgets('the ? tile is there only when the list has that group', (
    tester,
  ) async {
    await openFast(tester, sections: _letters(withUnknown: true));
    await _openSheet(tester);
    expect(_tile('?', enabled: true), findsOneWidget);
  });

  testWidgets('the group on screen is the selected tile', (tester) async {
    final h = await openFast(tester, sections: _letters(), scrolled: false);
    h.scroll.jumpTo([h.target].offsetOf(600, 1e9)!);
    await tester.pump();
    await _openSheet(tester);
    expect(bySelected('C'), findsOneWidget);
    expect(bySelected('A'), findsNothing);
  });

  testWidgets('groups: a 3 column grid of the groups that exist, with counts', (
    tester,
  ) async {
    await openFast(tester, sections: groupsOf(1000, per: 200));
    await _openSheet(tester);
    expect(find.text('200 songs'), findsNWidgets(5));
    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(y('G2'), y('G0'));
    expect(y('G3'), greaterThan(y('G2')));
    expect(find.text('B'), findsNothing, reason: 'no letter grid for groups');
    expect(bySelected('G0, 200 songs'), findsOneWidget);
  });

  testWidgets('many groups scroll inside the sheet', (tester) async {
    await openFast(tester, sections: groupsOf(1000, per: 10));
    await _openSheet(tester);
    expect(find.text('G99'), findsNothing);
    await tester.drag(find.byType(GridView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('G99'), findsOneWidget);
    expect(find.text('G0'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a tile closes the sheet, jumps to the group and flashes its row',
    (tester) async {
      final h = await openFast(tester, sections: groupsOf(1000, per: 200));
      await _openSheet(tester);
      await tester.tap(find.text('G3'));
      await tester.pump();
      await tester.pump(KMotion.normal);
      await tester.pump(KMotion.normal);
      expect(find.text('Jump to'), findsNothing);
      final max = h.scroll.position.maxScrollExtent;
      expect(h.scroll.offset, [h.target].offsetOf(600, max));
      expect(byFastScrollFlash, findsOneWidget);
      await tester.pump(KMotion.jumpFlash);
      expect(byFastScrollFlash, findsNothing, reason: 'flashes once');
      await settleFast(tester);
    },
  );

  testWidgets('reduced motion: the flash stays still, then goes', (
    tester,
  ) async {
    await openFast(
      tester,
      sections: groupsOf(1000, per: 200),
      reduceMotion: true,
    );
    await _openSheet(tester);
    await tester.tap(find.text('G1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(byFastScrollFlash, findsOneWidget);
    await tester.pump(KMotion.jumpFlash);
    expect(byFastScrollFlash, findsNothing);
    await settleFast(tester);
  });

  testWidgets('dismissing the sheet changes nothing', (tester) async {
    final h = await openFast(tester, sections: groupsOf(1000, per: 200));
    final before = h.scroll.offset;
    await _openSheet(tester);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(find.text('Jump to'), findsNothing);
    expect(h.scroll.offset, before);
    expect(byFastScrollFlash, findsNothing);
    await settleFast(tester);
  });

  testWidgets('no sheet texts: a tap on the thumb does nothing', (
    tester,
  ) async {
    final h = await openFast(tester, sections: groupsOf(1000), sheet: false);
    final before = h.scroll.offset;
    await _openSheet(tester);
    expect(find.text('Jump to'), findsNothing);
    expect(h.scroll.offset, before);
    await settleFast(tester);
  });

  testWidgets('200 % text: the tiles grow and nothing overflows', (
    tester,
  ) async {
    await openFast(
      tester,
      sections: KFastScrollSections(
        sections: const [
          KFastScrollSection(label: 'No album', firstIndex: 0, count: 600),
          KFastScrollSection(label: 'Two to four', firstIndex: 600, count: 400),
        ],
      ),
      textScale: 2,
    );
    await _openSheet(tester);
    final tile = find.ancestor(
      of: find.text('No album'),
      matching: find.byType(KPressable),
    );
    expect(tester.getSize(tile).height, greaterThan(100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('200 % text on the letter grid keeps every letter in its tile', (
    tester,
  ) async {
    await openFast(tester, sections: _letters(), textScale: 2);
    await _openSheet(tester);
    expect(tester.takeException(), isNull);
    expect(_tile('A', enabled: true), findsOneWidget);
  });
}
