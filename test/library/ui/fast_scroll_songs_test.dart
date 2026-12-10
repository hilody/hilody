import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/list_view_prefs.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/library/state/browse/list_prefs_providers.dart';
import 'package:kanaru/src/library/state/browse/selection_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/library/ui/songs/song_tile.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

const _desktop = 1300.0;

/// 20 "Ann" songs of 2019 then 20 "Bob" songs of 2020, plus "Mike" and
/// "Zed" (the audio shortcut letter and a last group).
Future<LibraryHarness> _pump(
  WidgetTester tester, {
  double width = _desktop,
  int bobs = 20,
  Widget Function(Widget page)? header,
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/songs',
    width: width,
    height: width > 1000 ? 800 : 844,
    header: header,
  );
  Future<void> add(String title, int year) => addLibraryTrack(
    h.db,
    source: h.sourceId,
    locator: '$title.flac',
    title: title,
    artists: ['Artist $title'],
    album: 'Album $title',
    year: year,
    durationMs: 180000,
  );
  for (var i = 1; i <= 20; i++) {
    await add('Ann ${i.toString().padLeft(2, '0')}', 2019);
  }
  for (var i = 1; i <= bobs; i++) {
    await add('Bob ${i.toString().padLeft(2, '0')}', 2020);
  }
  await add('Mike', 2021);
  await add('Zed', 2021);
  await h.settle(tester);
  return h;
}

KFastScroller _scroller(WidgetTester tester) =>
    tester.widget<KFastScroller>(find.byType(KFastScroller));

List<String> _labels(WidgetTester tester) => [
  for (final s
      in _scroller(tester).sections?.sections ?? const <KFastScrollSection>[])
    s.label,
];

Future<void> _type(
  WidgetTester tester,
  String ch,
  LogicalKeyboardKey key,
) async {
  await tester.sendKeyEvent(key, character: ch);
  await tester.pump();
}

Future<void> _settleTip(WidgetTester tester) =>
    tester.pump(KMotion.typeAheadReset);

void main() {
  testWidgets('the groups follow the sort and the count follows the filter', (
    tester,
  ) async {
    final h = await _pump(tester);
    expect(_labels(tester), ['A', 'B', 'M', 'Z']);
    expect(_scroller(tester).jumpSheet?.subtitle, 'Sorted by name · 42 songs');

    await h.container
        .read(libraryListViewsProvider.notifier)
        .setSort(BrowseList.songs, SortOrder.by(SortCriterion.year));
    await h.settle(tester);
    expect(_labels(tester), ['2019', '2020', '2021']);
    expect(_scroller(tester).jumpSheet?.subtitle, startsWith('Sorted by year'));

    await tester.tap(byIconButton('Filter'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'bob');
    await h.settle(tester);
    expect(_labels(tester), ['2020']);
    expect(_scroller(tester).jumpSheet?.subtitle, 'Sorted by year · 20 songs');
    await unmountApp(tester);
  });

  testWidgets('a filter that matches nothing leaves no bar', (tester) async {
    final handle = tester.ensureSemantics();
    final h = await _pump(tester);
    expect(find.bySemanticsLabel('Fast scroll'), findsOneWidget);
    await tester.tap(byIconButton('Filter'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'no such song');
    await h.settle(tester);
    expect(find.byType(SongTile), findsNothing);
    expect(find.bySemanticsLabel('Fast scroll'), findsNothing);
    handle.dispose();
    await unmountApp(tester);
  });

  testWidgets('on the phone a long list has the thumb, a short one not', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final h = await _pump(tester, width: 390);
    expect(find.bySemanticsLabel('Fast scroll'), findsOneWidget);
    await tester.tap(byIconButton('Filter'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zed');
    await h.settle(tester);
    expect(find.byType(SongTile), findsOneWidget);
    expect(find.bySemanticsLabel('Fast scroll'), findsNothing);
    handle.dispose();
    await unmountApp(tester);
  });

  group('type to jump (desktop)', () {
    testWidgets('lands on the first song of the typed name, with focus', (
      tester,
    ) async {
      await _pump(tester);
      await _type(tester, 'b', LogicalKeyboardKey.keyB);
      final extent = KMediaCard.extentOf(
        MediaQuery.textScalerOf(tester.element(find.byType(KFastScroller))),
      );
      expect(_scroller(tester).controller.offset, 20 * extent);
      expect(find.text('Jump to name: b'), findsOneWidget);
      await tester.pump();
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<SongTile>();
      expect(focused?.info.title, 'Bob 01');
      await _settleTip(tester);
    });

    testWidgets('a name nobody has says so and stays put', (tester) async {
      await _pump(tester);
      await _type(tester, 'q', LogicalKeyboardKey.keyQ);
      expect(_scroller(tester).controller.offset, 0);
      expect(find.text('No name starting with q'), findsOneWidget);
      await _settleTip(tester);
    });

    testWidgets('sorted by year, typing matches the song title', (
      tester,
    ) async {
      final h = await _pump(tester);
      await h.container
          .read(libraryListViewsProvider.notifier)
          .setSort(BrowseList.songs, SortOrder.by(SortCriterion.year));
      await h.settle(tester);
      await _type(tester, 'z', LogicalKeyboardKey.keyZ);
      // "Zed" is the last row: the list lands at its end.
      expect(
        _scroller(tester).controller.offset,
        _scroller(tester).controller.position.maxScrollExtent,
      );
      expect(find.text('Jump to song title: z'), findsOneWidget);
      await _settleTip(tester);
    });

    testWidgets('M, [ and ] belong to the audio shortcuts: no jump', (
      tester,
    ) async {
      await _pump(tester);
      await _type(tester, 'm', LogicalKeyboardKey.keyM);
      await _type(tester, '[', LogicalKeyboardKey.bracketLeft);
      await _type(tester, ']', LogicalKeyboardKey.bracketRight);
      expect(_scroller(tester).controller.offset, 0);
      expect(find.textContaining('Jump to'), findsNothing);
      expect(find.textContaining('No name'), findsNothing);
    });

    testWidgets('typing in the filter field only filters', (tester) async {
      final h = await _pump(tester);
      await tester.tap(byIconButton('Filter'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await _type(tester, 'z', LogicalKeyboardKey.keyZ);
      expect(_scroller(tester).controller.offset, 0);
      expect(find.textContaining('Jump to'), findsNothing);
      expect(find.textContaining('No name'), findsNothing);
      await h.settle(tester);
      await unmountApp(tester);
    });

    testWidgets('keys still jump while focus sits on the sidebar', (
      tester,
    ) async {
      // A stand-in for the shell's sidebar: a focusable outside the page's
      // navigator (the real shell is not pumped here).
      final sidebar = FocusNode(debugLabel: 'sidebar');
      addTearDown(sidebar.dispose);
      await _pump(
        tester,
        header: (page) => Row(
          children: [
            SizedBox(
              width: 100,
              child: Focus(focusNode: sidebar, child: const SizedBox()),
            ),
            Expanded(child: page),
          ],
        ),
      );
      sidebar.requestFocus();
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, sidebar);
      await _type(tester, 'b', LogicalKeyboardKey.keyB);
      expect(_scroller(tester).controller.offset, greaterThan(0));
      expect(find.text('Jump to name: b'), findsOneWidget);
      await _settleTip(tester);
    });

    testWidgets('the hint leaves room for the selection panel', (tester) async {
      final h = await _pump(tester);
      expect(_scroller(tester).typeAheadTipInset, 0);
      h.container.read(librarySelectionProvider.notifier).toggle(TrackId(1));
      await tester.pump();
      expect(_scroller(tester).typeAheadTipInset, greaterThan(0));
      await unmountApp(tester);
    });

    testWidgets('Home and End go to the ends', (tester) async {
      await _pump(tester);
      final c = _scroller(tester).controller;
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      expect(c.offset, c.position.maxScrollExtent);
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pump();
      expect(c.offset, 0);
    });

    testWidgets('the grid reports its columns and a jump lands on its row', (
      tester,
    ) async {
      final h = await _pump(tester);
      await h.container
          .read(libraryListViewsProvider.notifier)
          .setView(BrowseList.songs, CollectionView.grid);
      await h.settle(tester);
      final target = _scroller(tester).targets.single;
      expect(target.columns, greaterThan(1));
      await _type(tester, 'b', LogicalKeyboardKey.keyB);
      final c = _scroller(tester).controller;
      expect(c.offset, target.rowTop(20).clamp(0, c.position.maxScrollExtent));
      expect(find.text('Jump to name: b'), findsOneWidget);
      await _settleTip(tester);
    });
  });
}
