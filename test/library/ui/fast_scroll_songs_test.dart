import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/data/browse/song_sections_query.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/list_view_prefs.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/library/state/browse/list_prefs_providers.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/state/browse/selection_providers.dart';
import 'package:kanaru/src/library/state/favorites_providers.dart';
import 'package:kanaru/src/library/state/browse/song_list_providers.dart';
import 'package:kanaru/src/library/state/browse/type_ahead_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/library/ui/songs/song_tile.dart';
import 'package:kanaru/src/library/ui/browse/library_routes.dart';
import 'package:kanaru/src/playback/domain/repeat_mode.dart';
import 'package:kanaru/src/playback/state/playback_settings_providers.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../database/support/test_db.dart' show addSource;
import '../../shell/support/desktop_now_playing_host.dart';
import '../../support/async_settle.dart';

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
  List<Override> overrides = const [],
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/songs',
    width: width,
    height: width > 1000 ? 800 : 844,
    header: header,
    overrides: overrides,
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

    testWidgets('the jump focuses the row itself, not a button in it', (
      tester,
    ) async {
      final h = await _pump(tester);
      await _type(tester, 'b', LogicalKeyboardKey.keyB);
      await tester.pump();
      await tester.pump();
      final node = FocusManager.instance.primaryFocus!;
      // The row's own node: the heart inside it is not the focused widget.
      expect(node.debugLabel, 'KMediaCard');
      final id = node.context!
          .findAncestorWidgetOfExactType<SongTile>()!
          .info
          .id;
      expect(h.container.read(isFavoriteProvider(id)), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(
        h.container.read(isFavoriteProvider(id)),
        isFalse,
        reason: 'Enter acts on the row, it does not press the heart',
      );
      await _settleTip(tester);
      await unmountApp(tester);
    });

    testWidgets('a name nobody has says so and stays put', (tester) async {
      await _pump(tester);
      await _type(tester, 'q', LogicalKeyboardKey.keyQ);
      expect(_scroller(tester).controller.offset, 0);
      expect(find.text('No name starting with q'), findsOneWidget);
      await _settleTip(tester);
    });

    testWidgets('an answer that arrives after a sort change does not jump', (
      tester,
    ) async {
      final answer = Completer<TrackId?>();
      // The year order never finishes loading: the list keeps the title
      // order while the sort chip already says year.
      final yearLoading = StreamController<SongListData>();
      addTearDown(yearLoading.close);
      final h = await _pump(
        tester,
        overrides: [
          songTypeAheadProvider.overrideWithValue(
            (key, prefix) => answer.future,
          ),
          songListDataProvider.overrideWith(
            (ref, key) => key.sort.primary.criterion == SortCriterion.year
                ? yearLoading.stream
                : Stream.fromFuture(
                    songListData(
                      ref.watch(appDatabaseProvider),
                      key.scope,
                      key.sort,
                      key.filter,
                    ),
                  ),
          ),
        ],
      );
      final byTitle = (
        scope: const SongScope.all(),
        sort: SortOrder.by(SortCriterion.title),
        filter: '',
      );
      final ids = await h.container.read(songIdsProvider(byTitle).future);
      // The sort has just changed: the rows still show the old order and
      // the new ids are not loaded when the key is typed and answered.
      await h.container
          .read(libraryListViewsProvider.notifier)
          .setSort(BrowseList.songs, SortOrder.by(SortCriterion.year));
      await tester.pump();
      await _type(tester, 'z', LogicalKeyboardKey.keyZ);
      answer.complete(ids.last);
      await tester.pump();
      expect(_scroller(tester).controller.offset, 0);
      expect(find.textContaining('Jump to'), findsNothing);
      await h.settle(tester);
      await _settleTip(tester);
      await unmountApp(tester);
    });

    testWidgets('an answer typed before a sort change does not jump', (
      tester,
    ) async {
      final answer = Completer<TrackId?>();
      // The year order never finishes loading, so the list keeps showing the
      // title order (the ids of the typed key still match the rows).
      final yearLoading = StreamController<SongListData>();
      addTearDown(yearLoading.close);
      final h = await _pump(
        tester,
        overrides: [
          songTypeAheadProvider.overrideWithValue(
            (key, prefix) => answer.future,
          ),
          songListDataProvider.overrideWith(
            (ref, key) => key.sort.primary.criterion == SortCriterion.year
                ? yearLoading.stream
                : Stream.fromFuture(
                    songListData(
                      ref.watch(appDatabaseProvider),
                      key.scope,
                      key.sort,
                      key.filter,
                    ),
                  ),
          ),
        ],
      );
      final byTitle = (
        scope: const SongScope.all(),
        sort: SortOrder.by(SortCriterion.title),
        filter: '',
      );
      final ids = await h.container.read(songIdsProvider(byTitle).future);
      // Typed under the title order, the answer still on its way.
      await _type(tester, 'z', LogicalKeyboardKey.keyZ);
      await h.container
          .read(libraryListViewsProvider.notifier)
          .setSort(BrowseList.songs, SortOrder.by(SortCriterion.year));
      await tester.pump();
      answer.complete(ids.last);
      await tester.pump();
      await tester.pump();
      expect(_scroller(tester).controller.offset, 0);
      expect(find.textContaining('Jump to'), findsNothing);
      await h.settle(tester);
      await _settleTip(tester);
      await unmountApp(tester);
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

    testWidgets(
      'M and brackets change sound mid-name without jumping, Ctrl+R repeats, Down moves one row',
      (tester) async {
        final host = await pumpDesktopShell(tester, routes: [libraryRoute()]);
        await host.run(tester, () => host.h.c.setVolume(60));
        // Not in runAsync: a real-zone insert waits forever on drift's lock
        // held by the shell's fake-zone streams (as `_pump` adds them).
        final db = host.h.db;
        final source = await addSource(db);
        for (final name in ['Ann', 'Bob', 'Mike']) {
          for (var i = 0; i < 20; i++) {
            final title = '$name ${i.toString().padLeft(2, '0')}';
            await addLibraryTrack(
              db,
              source: source,
              locator: '$title.flac',
              title: title,
            );
          }
        }
        host.routerRef.go('/library/songs');
        await settleIo(tester, rounds: 5, step: const Duration(seconds: 2));
        await _type(tester, 'b', LogicalKeyboardKey.keyB);
        await settleIo(tester);
        String? focusedSong() => FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<SongTile>()
            ?.info
            .title;
        expect(focusedSong(), 'Bob 00');
        final offset = _scroller(tester).controller.offset;
        expect(offset, greaterThan(0));
        Future<void> shortcut(LogicalKeyboardKey key, String char) async {
          await host.run(tester, () async {
            await tester.sendKeyEvent(key, character: char);
          });
          expect(find.text('Jump to name: b'), findsOneWidget);
          expect(focusedSong(), 'Bob 00');
          expect(_scroller(tester).controller.offset, offset);
        }

        await shortcut(LogicalKeyboardKey.keyM, 'm');
        expect(host.container.read(volumeSettingProvider), 0);
        await shortcut(LogicalKeyboardKey.bracketLeft, '[');
        expect(host.container.read(speedProvider), 0.95);
        await shortcut(LogicalKeyboardKey.bracketRight, ']');
        expect(host.container.read(speedProvider), 1);
        await _type(tester, 'o', LogicalKeyboardKey.keyO);
        await settleIo(tester);
        expect(find.text('Jump to name: bo'), findsOneWidget);
        await _settleTip(tester);
        await host.run(tester, () async {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        });
        expect(host.container.read(repeatSettingProvider), RepeatMode.all);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(focusedSong(), 'Bob 01');
        expect(host.container.read(volumeSettingProvider), 0);
      },
    );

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

    testWidgets('a field just opened by its button takes the typing', (
      tester,
    ) async {
      final h = await _pump(tester);
      await tester.tap(byIconButton('Filter'));
      await tester.pumpAndSettle();
      await _type(tester, 'a', LogicalKeyboardKey.keyA);
      await _type(tester, 'b', LogicalKeyboardKey.keyB);
      // The field holds the keyboard, without a click on it.
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>(),
        isNotNull,
      );
      expect(_scroller(tester).controller.offset, 0);
      expect(find.textContaining('Jump to'), findsNothing);
      await h.settle(tester);
      await unmountApp(tester);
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
