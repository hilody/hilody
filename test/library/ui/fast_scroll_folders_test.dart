import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/list_view_prefs.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/library/domain/music_folder.dart';
import 'package:kanaru/src/library/state/browse/list_prefs_providers.dart';
import 'package:kanaru/src/library/ui/folders/folder_locations.dart';
import 'package:kanaru/src/library/ui/folders/folder_tile.dart';
import 'package:kanaru/src/platform/domain/storage_volumes.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

const _home = StorageVolume(root: '/home/u', kind: StorageVolumeKind.home);
const _desktop = 1300.0;

/// One music folder `Music` holding [subfolders] folders ("Alb NNN" for the
/// first half, "Dir NNN" for the rest), one song in each, and the loose songs
/// [direct] at its top.
Future<(LibraryHarness, MusicFolder)> _pump(
  WidgetTester tester, {
  int subfolders = 300,
  List<String> direct = const [],
  double width = _desktop,
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/folders',
    width: width,
    height: width > 1000 ? 800 : 844,
  );
  final folder = await h.addFolder(
    'Music',
    volume: _home,
    root: '/home/u/Music',
  );
  Future<void> add(String locator) => addLibraryTrack(
    h.db,
    source: folder.sourceId,
    locator: locator,
    title: locator.split('/').last,
  );
  for (var i = 1; i <= subfolders; i++) {
    final n = i.toString().padLeft(3, '0');
    await add(i <= subfolders ~/ 2 ? 'Alb $n/a.flac' : 'Dir $n/a.flac');
  }
  for (final d in direct) {
    await add('$d.flac');
  }
  await h.settle(tester);
  return (h, folder);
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

void main() {
  testWidgets('a tree level of 300 subfolders and no song has groups', (
    tester,
  ) async {
    await _pump(tester);
    final s = _scroller(tester);
    expect(s.targets, hasLength(2));
    expect(s.targets.first.itemCount, 300);
    expect(s.targets.last.itemCount, 0);
    expect(_labels(tester), ['A', 'D']);
    expect(s.jumpSheet?.subtitle, 'Sorted by name · 300 items');
  });

  testWidgets('a level has two targets: subfolders first, then the songs', (
    tester,
  ) async {
    await _pump(tester, direct: ['Amy', 'Zed']);
    final s = _scroller(tester);
    expect(s.targets.map((t) => t.itemCount), [300, 2]);
    // Sub-folder groups, then the songs' own: "A" comes back as a new cell.
    expect(_labels(tester), ['A', 'D', 'A', 'Z']);
    expect(s.sections!.sections[2].firstIndex, 300);
    expect(s.sections!.total, 302);
    expect(s.jumpSheet?.subtitle, 'Sorted by name · 302 items');
  });

  testWidgets('typing finds a subfolder first, then a song after them', (
    tester,
  ) async {
    await _pump(tester, direct: ['Amy', 'Zed']);
    await _type(tester, 'd', LogicalKeyboardKey.keyD);
    final s = _scroller(tester);
    final max = s.controller.position.maxScrollExtent;
    expect(s.controller.offset, s.targets.offsetOf(150, max));
    expect(find.text('Jump to name: d'), findsOneWidget);
    await tester.pump(KMotion.typeAheadReset);

    await _type(tester, 'z', LogicalKeyboardKey.keyZ);
    expect(s.controller.offset, s.targets.offsetOf(301, max));
    await tester.pump(KMotion.typeAheadReset);

    await _type(tester, 'q', LogicalKeyboardKey.keyQ);
    expect(find.text('No name starting with q'), findsOneWidget);
    await tester.pump(KMotion.typeAheadReset);
  });

  testWidgets('M, [ and ] do not jump in a folder', (tester) async {
    await _pump(tester, direct: ['Mike']);
    for (final (ch, key) in [
      ('m', LogicalKeyboardKey.keyM),
      ('[', LogicalKeyboardKey.bracketLeft),
      (']', LogicalKeyboardKey.bracketRight),
    ]) {
      await _type(tester, ch, key);
    }
    expect(_scroller(tester).controller.offset, 0);
    expect(find.textContaining('Jump to'), findsNothing);
  });

  testWidgets('the flat list is one target grouped by name or song count', (
    tester,
  ) async {
    final (h, _) = await _pump(tester, subfolders: 60);
    await h.container
        .read(libraryListViewsProvider.notifier)
        .setFolderView(FolderView.flat);
    await h.settle(tester);
    expect(find.byType(FolderTile), findsWidgets);
    var s = _scroller(tester);
    expect(s.targets, hasLength(1));
    expect(s.targets.single.itemCount, 60);
    expect(_labels(tester), ['A', 'D']);
    expect(s.jumpSheet?.subtitle, 'Sorted by name · 60 folders');

    await h.container
        .read(libraryListViewsProvider.notifier)
        .setSort(BrowseList.folders, SortOrder.by(SortCriterion.trackCount));
    await h.settle(tester);
    s = _scroller(tester);
    expect(_labels(tester), ['1']);

    await h.container
        .read(libraryListViewsProvider.notifier)
        .setSort(BrowseList.folders, SortOrder.by(SortCriterion.title));
    await h.settle(tester);
    await _type(tester, 'd', LogicalKeyboardKey.keyD);
    final max = s.controller.position.maxScrollExtent;
    expect(s.controller.offset, s.targets.offsetOf(30, max));
    await tester.pump(KMotion.typeAheadReset);
  });

  testWidgets('a folder opened from the flat list is the song list', (
    tester,
  ) async {
    final (h, folder) = await _pump(
      tester,
      subfolders: 2,
      direct: [
        for (var i = 0; i < 30; i++) 'Song ${i.toString().padLeft(2, '0')}',
      ],
    );
    h.router.go(
      FolderLocation(sourceUid: folder.sourceUid, key: '', flat: true).path,
    );
    await h.settle(tester);
    final s = _scroller(tester);
    expect(s.targets, hasLength(1));
    expect(s.targets.single.itemCount, 30);
    expect(_labels(tester), ['S']);
  });

  testWidgets('the phone has the thumb on a long level', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, width: 390);
    expect(find.bySemanticsLabel('Fast scroll'), findsOneWidget);
    handle.dispose();
  });

  testWidgets(
    'desktop: a breadcrumb jump up scrolls the folder left into view',
    (tester) async {
      final (h, folder) = await _pump(tester);
      h.router.go(
        FolderLocation(sourceUid: folder.sourceUid, key: 'Dir 290').path,
      );
      await h.settle(tester, rounds: 4);
      await tester.tap(find.text('~/Music'));
      await h.settle(tester, rounds: 6);
      final s = _scroller(tester);
      final max = s.controller.position.maxScrollExtent;
      // "Dir 290" is the 290th of the 300 rows: hidden, so the list moved to it.
      expect(s.controller.offset, s.targets.offsetOf(289, max));
      expect(find.text('Dir 290'), findsOneWidget);
      await unmountApp(tester);
    },
  );
}
