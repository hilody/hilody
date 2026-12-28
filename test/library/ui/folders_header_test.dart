import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/ui/folders/folder_locations.dart';
import 'package:hilody/src/library/ui/folders/folder_tile.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../support/icon_button_finders.dart';
import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

const _home = StorageVolume(root: '/home/u', kind: StorageVolumeKind.home);
const _sd = StorageVolume(
  root: '/storage/ABCD',
  kind: StorageVolumeKind.sdCard,
);

String _at(MusicFolder folder, String key) =>
    FolderLocation(sourceUid: folder.sourceUid, key: key).path;

/// One music folder `Music`: `Album A` (2 songs), `V-Pop/Singles/Deep` (2
/// songs) and one loose song.
Future<(LibraryHarness, MusicFolder)> _single(
  WidgetTester tester, {
  double width = 390,
  String initial = '/library/folders',
}) async {
  final h = await pumpLibrary(
    tester,
    initial: initial,
    width: width,
    height: width > 1000 ? 800 : 844,
  );
  final folder = await h.addFolder(
    'Music',
    volume: _home,
    root: '/home/u/Music',
  );
  for (final locator in [
    'Album A/01.flac',
    'Album A/02.flac',
    'V-Pop/Singles/Deep/a.flac',
    'V-Pop/Singles/Deep/b.flac',
    'loose.flac',
  ]) {
    await addLibraryTrack(
      h.db,
      source: folder.sourceId,
      locator: locator,
      title: locator.split('/').last,
    );
  }
  await h.settle(tester);
  return (h, folder);
}

/// `Music` with [count] folders `Dir NNN`, each with one song, and `Dir 290`
/// also holding a folder `Sub`.
Future<(LibraryHarness, MusicFolder)> _many(
  WidgetTester tester, {
  int count = 300,
  double width = 390,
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
  for (var i = 1; i <= count; i++) {
    await add('Dir ${i.toString().padLeft(3, '0')}/a.flac');
  }
  await add('Dir 290/Sub/b.flac');
  await h.settle(tester);
  return (h, folder);
}

KFastScroller _scroller(WidgetTester tester) =>
    tester.widget<KFastScroller>(find.byType(KFastScroller));

void main() {
  group('mobile header', () {
    testWidgets('the root of the only music folder: volume line, no way up', (
      tester,
    ) async {
      await _single(tester);
      expect(find.byType(KFolderHeader), findsOneWidget);
      // A home folder: the line is the directory that holds it, so the
      // folder's name is not shown twice.
      expect(find.text('~'), findsOneWidget);
      expect(find.text('Music'), findsOneWidget);
      // The bar holds what the folder holds.
      expect(find.text('2 folders · 1 song'), findsOneWidget);
      await unmountApp(tester);
    });

    testWidgets('a level shows its parents; a tap on the header goes up', (
      tester,
    ) async {
      final (h, folder) = await _single(tester);
      h.router.go(_at(folder, 'V-Pop/Singles/Deep'));
      await h.settle(tester, rounds: 4);
      expect(find.text('Music › V-Pop › Singles'), findsOneWidget);
      expect(find.text('2 songs'), findsOneWidget);
      await tester.tap(find.text('Music › V-Pop › Singles'));
      await h.settle(tester, rounds: 4);
      expect(h.location, _at(folder, 'V-Pop/Singles'));
      await unmountApp(tester);
    });

    testWidgets('a long press opens "Go to folder" with every level', (
      tester,
    ) async {
      final (h, folder) = await _single(tester);
      h.router.go(_at(folder, 'V-Pop/Singles/Deep'));
      await h.settle(tester, rounds: 4);
      await tester.longPress(find.text('Music › V-Pop › Singles'));
      await tester.pumpAndSettle();
      expect(find.text('Go to folder'), findsOneWidget);
      expect(find.byType(SelectionRow), findsNWidgets(4));
      expect(
        find.descendant(
          of: find.byType(SelectionRow),
          matching: find.text('~/Music'),
        ),
        findsNothing,
      );
      for (final level in ['Music', 'V-Pop', 'Singles', 'Deep']) {
        expect(
          find.descendant(
            of: find.byType(SelectionRow),
            matching: find.text(level),
          ),
          findsOneWidget,
          reason: level,
        );
      }
      await tester.tap(
        find.descendant(
          of: find.byType(SelectionRow),
          matching: find.text('V-Pop'),
        ),
      );
      await h.settle(tester, rounds: 4);
      expect(h.location, _at(folder, 'V-Pop'));
      await unmountApp(tester);
    });

    testWidgets('two music folders: the list has a header that is no button', (
      tester,
    ) async {
      final h = await pumpLibrary(tester, initial: '/library/folders');
      final a = await h.addFolder(
        'Music',
        volume: _home,
        root: '/home/u/Music',
      );
      final b = await h.addFolder(
        'Music',
        volume: _sd,
        root: '/storage/ABCD/Music',
      );
      await addLibraryTrack(h.db, source: a.sourceId, locator: 'x/1.flac');
      await addLibraryTrack(h.db, source: b.sourceId, locator: '1.flac');
      await h.settle(tester);
      expect(find.text('All folders'), findsOneWidget);
      expect(find.text('2 music folders'), findsOneWidget);
      // Neither a tap nor a long press does anything at the top.
      await tester.tap(find.text('All folders'));
      await tester.longPress(find.text('All folders'));
      await tester.pumpAndSettle();
      expect(find.text('Go to folder'), findsNothing);
      expect(h.location, '/library/folders');
      // One level in: "All folders" is the parent.
      await tester.tap(find.text('SD card'));
      await h.settle(tester, rounds: 4);
      expect(h.location, _at(b, ''));
      expect(find.text('SD card · Music'), findsOneWidget);
      await tester.tap(find.text('All folders'));
      await h.settle(tester, rounds: 4);
      expect(h.location, '/library/folders');
      await unmountApp(tester);
    });

    testWidgets('a folder opened from the flat list: parent is "All folders"', (
      tester,
    ) async {
      final (h, folder) = await _single(tester);
      await tester.tap(byIconButton('Flat list'));
      await h.settle(tester, rounds: 2);
      // The flat list has no header, just the count.
      expect(find.byType(KFolderHeader), findsNothing);
      await tester.tap(find.text('Deep'));
      await h.settle(tester, rounds: 4);
      expect(find.byType(KFolderHeader), findsOneWidget);
      expect(find.text('2 songs'), findsOneWidget);
      await tester.tap(find.text('All folders'));
      await h.settle(tester, rounds: 4);
      expect(h.location, FolderLocation.flatList.path);
      await unmountApp(tester);
      expect(folder.sourceUid, isNotEmpty);
    });

    testWidgets('desktop keeps the breadcrumb and has no header', (
      tester,
    ) async {
      final (h, folder) = await _single(tester, width: 1280);
      h.router.go(_at(folder, 'V-Pop/Singles'));
      await h.settle(tester, rounds: 4);
      expect(find.byType(KFolderHeader), findsNothing);
      expect(find.text('~/Music'), findsOneWidget);
      await unmountApp(tester);
    });
  });

  group('the folder just left', () {
    Future<void> goUpFromDir290(
      WidgetTester tester,
      LibraryHarness h,
      MusicFolder folder,
    ) async {
      h.router.go(_at(folder, 'Dir 290'));
      await h.settle(tester, rounds: 4);
      await tester.tap(find.text('Music').first);
      await h.settle(tester, rounds: 6);
    }

    testWidgets('header tap scrolls a hidden folder into view', (tester) async {
      final (h, folder) = await _many(tester);
      await goUpFromDir290(tester, h, folder);
      expect(h.location, _at(folder, ''));
      final s = _scroller(tester);
      final max = s.controller.position.maxScrollExtent;
      expect(s.controller.offset, s.targets.offsetOf(289, max));
      expect(find.text('Dir 290'), findsOneWidget);
      await unmountApp(tester);
    });

    testWidgets('Back does the same', (tester) async {
      final (h, folder) = await _many(tester);
      final first = _scroller(tester);
      first.controller.jumpTo(
        first.targets.offsetOf(289, first.controller.position.maxScrollExtent)!,
      );
      await tester.pump();
      await tester.tap(find.text('Dir 290'));
      await h.settle(tester, rounds: 4);
      expect(h.location, _at(folder, 'Dir 290'));
      await tester.binding.handlePopRoute();
      await h.settle(tester, rounds: 6);
      expect(h.location, '/library/folders');
      final s = _scroller(tester);
      final max = s.controller.position.maxScrollExtent;
      expect(s.controller.offset, s.targets.offsetOf(289, max));
      await unmountApp(tester);
    });

    testWidgets('a row tap and the view switch never reveal anything', (
      tester,
    ) async {
      final (h, folder) = await _many(tester);
      KFastScrollerState state() =>
          tester.state<KFastScrollerState>(find.byType(KFastScroller));
      // Scrolled down the list, a row tap opens the level without a reveal.
      _scroller(tester).controller.jumpTo(600);
      await h.settle(tester, rounds: 2);
      await tester.tap(find.byType(FolderTile).first);
      await h.settle(tester, rounds: 4);
      expect(h.location, isNot('/library/folders'));
      expect(_scroller(tester).reveal, isNull);
      expect(state().debugFlashIndex, isNull);

      h.router.go(_at(folder, 'Dir 290'));
      await h.settle(tester, rounds: 4);
      await tester.tap(byIconButton('Flat list'));
      await h.settle(tester, rounds: 6);
      // In the flat list "Dir 290" is far down; nothing scrolled to it.
      expect(_scroller(tester).reveal, isNull);
      expect(state().debugFlashIndex, isNull);
      expect(_scroller(tester).controller.offset, 0);
      await unmountApp(tester);
    });

    testWidgets(
      'one music folder at its root: a long press opens the sheet with the music folder only',
      (tester) async {
        final (h, _) = await _single(tester);
        await tester.longPress(find.text('Music'));
        await tester.pumpAndSettle();
        expect(find.text('Go to folder'), findsOneWidget);
        final rows = tester
            .widgetList<SelectionRow>(find.byType(SelectionRow))
            .toList();
        expect(rows, hasLength(1));
        expect(rows.single.selected, isTrue);
        final rowMusic = find.descendant(
          of: find.byType(SelectionRow),
          matching: find.text('Music'),
        );
        expect(rowMusic, findsOneWidget);
        await tester.tap(rowMusic);
        await h.settle(tester, rounds: 4);
        expect(find.text('Go to folder'), findsNothing);
        expect(h.location, '/library/folders');
        await unmountApp(tester);
      },
    );

    testWidgets('a jump up from the flat view reveals the folder in the list', (
      tester,
    ) async {
      final (h, folder) = await _many(tester);
      await tester.tap(byIconButton('Flat list'));
      await h.settle(tester, rounds: 4);
      h.router.go(
        FolderLocation(
          sourceUid: folder.sourceUid,
          key: 'Dir 290',
          flat: true,
        ).path,
      );
      await h.settle(tester, rounds: 4);
      await tester.tap(find.text('All folders'));
      await h.settle(tester, rounds: 6);
      final s = _scroller(tester);
      expect(s.controller.offset, greaterThan(0));
      expect(find.text('Dir 290'), findsOneWidget);
      await unmountApp(tester);
    });
  });
}
