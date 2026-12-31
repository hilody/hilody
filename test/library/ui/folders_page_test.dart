import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/list_view_prefs.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/state/browse/folder_providers.dart';
import 'package:hilody/src/library/state/browse/list_prefs_providers.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/ui/browse/play_shuffle_buttons.dart';
import 'package:hilody/src/library/ui/folders/folder_locations.dart';
import 'package:hilody/src/library/ui/folders/folder_play.dart';
import 'package:hilody/src/library/ui/folders/folder_slivers.dart';
import 'package:hilody/src/library/ui/folders/folder_tile.dart';
import 'package:hilody/src/library/ui/folders/folders_view_switch.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/async_settle.dart';
import '../../support/fake_playback_commands.dart';
import '../browse/support/library_fixture.dart';
import 'menus/menu_pump.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';
import '../../support/icon_button_finders.dart';
import '../../support/row_fill_finders.dart';

const _home = StorageVolume(root: '/home/u', kind: StorageVolumeKind.home);
const _sd = StorageVolume(
  root: '/storage/ABCD',
  kind: StorageVolumeKind.sdCard,
);

/// A music folder `Music` with:
///   Album A/01.flac, Album A/02.flac
///   V-Pop/Singles/Deep/a.flac            (V-Pop and Singles hold no file)
///   V-Pop/Singles/Deep/b.flac
///   loose.flac
Future<(LibraryHarness, MusicFolder)> _single(
  WidgetTester tester, {
  FakePlaybackCommands? playback,
  String initial = '/library/folders',
  double width = 390,
}) async {
  final h = await pumpLibrary(
    tester,
    initial: initial,
    playback: playback,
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
  await add('Album A/01.flac');
  await add('Album A/02.flac');
  await add('V-Pop/Singles/Deep/a.flac');
  await add('V-Pop/Singles/Deep/b.flac');
  await add('loose.flac');
  await h.settle(tester);
  return (h, folder);
}

String _at(MusicFolder folder, String key) =>
    FolderLocation(sourceUid: folder.sourceUid, key: key).path;

void main() {
  testWidgets(
    'the open folder menu plays the whole tree with the folder context',
    (tester) async {
      final playback = FakePlaybackCommands();
      final (h, folder) = await _single(tester, playback: playback);
      await tester.tap(
        find.descendant(
          of: find.byType(FoldersViewSwitch),
          matching: byIconButton('More options'),
        ),
      );
      await pumpMenu(tester);
      expect(find.text('Go to'), findsNothing);
      expect(find.text('Shuffle'), findsOneWidget);
      await tester.tap(find.text('Play'));
      await pumpMenu(tester);
      final call = playback.calls.single as PlayTracksCall;
      expect(
        call.tracks,
        await songIds(
          h.db,
          folderPlayScope(folder.sourceId, ''),
          SortOrder.by(SortCriterion.title),
          '',
        ),
      );
      expect(
        call.context,
        folderPlayContext(folder.sourceUid, '', folder.name),
      );
      await unmountApp(tester);
    },
  );

  testWidgets('Try again reads it again', (tester) async {
    var reads = 0;
    final h = await pumpLibrary(
      tester,
      initial: '/library/folders',
      overrides: [
        folderTreesProvider.overrideWith(
          (ref) => ++reads == 1
              ? Stream.error(StateError('boom'))
              : Stream.value(const []),
        ),
      ],
    );
    await addLibraryTrack(h.db, source: h.sourceId, locator: 'a.flac');
    await h.settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Could not load the list'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await h.settle(tester);
    expect(find.text('Could not load the list'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('one music folder opens into it: folders first, then its songs', (
    tester,
  ) async {
    final (h, _) = await _single(tester);
    expect(find.byType(FolderTile), findsNWidgets(2));
    // "V-Pop" holds no file and has one subfolder: a chain down to Deep.
    expect(find.text('V-Pop › Singles › Deep'), findsOneWidget);
    expect(find.text('Album A'), findsOneWidget);
    expect(find.text('2 songs'), findsNWidgets(2));
    expect(find.text('Songs in this folder · 1'), findsOneWidget);
    expect(h.songTitles(tester), ['loose.flac']);
    await unmountApp(tester);
  });

  testWidgets(
    'chains are one row, or one row per folder with the setting off',
    (tester) async {
      final (h, _) = await _single(tester);
      await h.container.read(compactFoldersProvider.notifier).set(false);
      await h.settle(tester, rounds: 4);
      expect(find.text('V-Pop'), findsOneWidget);
      expect(find.text('V-Pop › Singles › Deep'), findsNothing);
      await unmountApp(tester);
    },
  );

  testWidgets('folder rows paint the neutral row fill', (tester) async {
    await _single(tester);
    expectRowFilled(tester, within: find.byType(FolderTile));
    await unmountApp(tester);
  });

  testWidgets('a folder row opens its level in place; a chain opens its end', (
    tester,
  ) async {
    final (h, folder) = await _single(tester);
    await tester.tap(find.text('V-Pop › Singles › Deep'));
    await h.settle(tester, rounds: 4);
    expect(h.location, _at(folder, 'V-Pop/Singles/Deep'));
    expect(h.songTitles(tester), ['a.flac', 'b.flac']);
    expect(find.text('Songs in this folder · 2'), findsOneWidget);
    // The mobile shell shows the header, not a breadcrumb with a "…" button.
    expect(find.text('Music › V-Pop › Singles'), findsOneWidget);
    expect(find.byTooltip('Hidden levels'), findsNothing);
    await unmountApp(tester);
  });

  for (final (name, width) in [('mobile', 390.0), ('desktop', 1280.0)]) {
    testWidgets('$name: the songs heading lines up with the song covers', (
      tester,
    ) async {
      final (h, _) = await _single(tester, width: width);
      await tester.tap(find.text('V-Pop › Singles › Deep'));
      await h.settle(tester, rounds: 4);
      final heading = tester.getRect(find.text('Songs in this folder · 2'));
      final cover = tester.getRect(find.byType(TrackCover).first);
      expect(heading.left, closeTo(cover.left, 0.5));
      await unmountApp(tester);
    });
  }

  testWidgets('a tap on a song plays the level with a folder context', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final (h, folder) = await _single(tester, playback: playback);
    await tester.tap(find.text('loose.flac'));
    await tester.pump();
    final call = playback.calls.single as PlayTracksCall;
    expect(call.tracks.length, 1);
    expect(call.context.kind, PlayContextKind.folder);
    expect(call.context.ref, '${folder.sourceUid}:');
    expect(h.playback, same(playback));
    await unmountApp(tester);
  });

  for (final (name, width) in [('mobile', 390.0), ('desktop', 1280.0)]) {
    testWidgets('$name: a folder level has no play all or shuffle buttons', (
      tester,
    ) async {
      final (h, _) = await _single(tester, width: width);
      expect(find.byType(PlayShuffleButtons), findsNothing);
      expect(find.byTooltip('Shuffle'), findsNothing);
      // The rows of the level still show, each with its own play button.
      expect(find.byType(FolderTile), findsWidgets);
      await unmountApp(tester);
      expect(h.location, '/library/folders');
    });
  }

  testWidgets('two music folders with one name: a list that tells them apart', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/folders');
    final a = await h.addFolder('Music', volume: _home, root: '/home/u/Music');
    final b = await h.addFolder(
      'Music',
      volume: _sd,
      root: '/storage/ABCD/Music',
    );
    await addLibraryTrack(h.db, source: a.sourceId, locator: 'x/1.flac');
    await addLibraryTrack(h.db, source: b.sourceId, locator: '1.flac');
    await addLibraryTrack(h.db, source: b.sourceId, locator: '2.flac');
    await h.settle(tester);
    expect(find.byType(FolderTile), findsNWidgets(2));
    expect(find.text('~/Music'), findsOneWidget);
    expect(find.text('SD card'), findsOneWidget);
    expect(find.text('2 songs · 0 folders'), findsOneWidget);
    expect(find.byIcon(KIcons.sdCard), findsOneWidget);
    await tester.tap(find.text('SD card'));
    await h.settle(tester, rounds: 4);
    expect(h.location, _at(b, ''));
    await unmountApp(tester);
  });

  testWidgets('Back climbs one level at a time, then leaves the tab', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/folders');
    final a = await h.addFolder('Music', volume: _home, root: '/home/u/Music');
    final other = await h.addFolder('Other', root: '/mnt/Other');
    await addLibraryTrack(h.db, source: a.sourceId, locator: 'A/B/C/x.flac');
    await addLibraryTrack(h.db, source: a.sourceId, locator: 'A/y.flac');
    await addLibraryTrack(h.db, source: other.sourceId, locator: 'z.flac');
    await h.settle(tester);
    // Top: the music folders.
    expect(h.location, '/library/folders');
    await tester.tap(find.text('Music'));
    await h.settle(tester, rounds: 4);
    await tester.tap(find.text('A'));
    await h.settle(tester, rounds: 4);
    await tester.tap(find.text('B › C'));
    await h.settle(tester, rounds: 4);
    expect(h.location, _at(a, 'A/B/C'));
    // "B" holds no file and only "C": it is a link of a chain row, but Back
    // still goes through it, one real level at a time.
    for (final key in ['A/B', 'A', '']) {
      await tester.binding.handlePopRoute();
      await h.settle(tester, rounds: 4);
      expect(h.location, _at(a, key));
    }
    await tester.binding.handlePopRoute();
    await h.settle(tester, rounds: 4);
    expect(h.location, '/library/folders');
    expect(find.text('Other'), findsOneWidget);
    // At the top of the tab Back is not handled: the app leaves.
    expect(await tester.binding.handlePopRoute(), isFalse);
    await unmountApp(tester);
  });

  testWidgets('opened from another page, Back climbs then returns to it', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/probe');
    final a = await h.addFolder('Music', volume: _home, root: '/home/u/Music');
    await addLibraryTrack(h.db, source: a.sourceId, locator: 'A/B/x.flac');
    await addLibraryTrack(h.db, source: a.sourceId, locator: 'A/y.flac');
    await addLibraryTrack(h.db, source: a.sourceId, locator: 'A/z.flac');
    await h.settle(tester);
    h.router.push(_at(a, 'A'));
    await tester.pumpAndSettle();
    await h.settle(tester, rounds: 1);
    await tester.tap(find.text('B'));
    await h.settle(tester, rounds: 4);
    expect(h.location, _at(a, 'A/B'));
    await tester.binding.handlePopRoute();
    await h.settle(tester, rounds: 4);
    expect(h.location, _at(a, 'A'));
    // The level it was opened at: Back now returns to the page below.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(h.location, '/probe');
    expect(find.text('probe page'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('a level that no longer exists opens its nearest ancestor', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/folders');
    final a = await h.addFolder('Music', volume: _home, root: '/home/u/Music');
    await addLibraryTrack(h.db, source: a.sourceId, locator: 'A/x.flac');
    await addLibraryTrack(h.db, source: a.sourceId, locator: 'A/Gone/y.flac');
    await h.settle(tester);
    h.router.go(_at(a, 'A/Gone'));
    await h.settle(tester, rounds: 4);
    expect(find.text('y.flac'), findsOneWidget);
    // Remove the folder's file: its level falls back to "A".
    await h.db.customUpdate(
      "UPDATE tracks SET status = 'missing', missing_since = 1 WHERE locator = 'A/Gone/y.flac'",
      updates: {h.db.tracks},
    );
    await h.settle(tester);
    expect(find.text('x.flac'), findsOneWidget);
    expect(find.text('y.flac'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('the flat view lists folders with songs and opens one alone', (
    tester,
  ) async {
    final (h, folder) = await _single(tester);
    await tester.tap(byIconButton('Flat list'));
    await h.settle(tester, rounds: 2);
    expect(
      h.container.read(libraryListViewsProvider).folderView,
      FolderView.flat,
    );
    expect(find.text('3 folders'), findsOneWidget);
    expect(find.byType(FolderTile), findsNWidgets(3));
    // Rows: name, folders above, song count.
    expect(find.text('Music › V-Pop › Singles'), findsOneWidget);
    await tester.tap(find.text('Deep'));
    await h.settle(tester, rounds: 4);
    expect(
      h.location,
      FolderLocation(
        sourceUid: folder.sourceUid,
        key: 'V-Pop/Singles/Deep',
        flat: true,
      ).path,
    );
    expect(
      find.text('2 songs in this folder (not including subfolders)'),
      findsOneWidget,
    );
    expect(h.songTitles(tester), ['a.flac', 'b.flac']);
    expect(find.text('All folders'), findsOneWidget);
    // Back returns to the flat list.
    await tester.binding.handlePopRoute();
    await h.settle(tester, rounds: 4);
    expect(find.byType(FolderTile), findsNWidgets(3));
    await unmountApp(tester);
  });

  testWidgets('the flat list filters by name and by the folders above', (
    tester,
  ) async {
    final (h, _) = await _single(tester);
    await h.container
        .read(libraryListViewsProvider.notifier)
        .setFolderView(FolderView.flat);
    await h.settle(tester, rounds: 4);
    await tester.tap(byIconButton('Filter'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'singles');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(FolderTile), findsOneWidget);
    expect(find.text('1 / 3 folders'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('with merging off Back steps through every folder', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/folders');
    final a = await h.addFolder('Music', volume: _home, root: '/home/u/Music');
    await addLibraryTrack(h.db, source: a.sourceId, locator: 'A/B/C/x.flac');
    await h.settle(tester);
    await h.container.read(compactFoldersProvider.notifier).set(false);
    await h.settle(tester, rounds: 4);
    for (final name in ['A', 'B', 'C']) {
      await tester.tap(find.text(name));
      await h.settle(tester, rounds: 4);
    }
    expect(h.location, _at(a, 'A/B/C'));
    // The only music folder is the top of the tab, under one address.
    for (final place in [_at(a, 'A/B'), _at(a, 'A'), '/library/folders']) {
      await tester.binding.handlePopRoute();
      await h.settle(tester, rounds: 4);
      expect(h.location, place);
    }
    expect(find.text('A'), findsOneWidget);
    // Nothing is left to climb: the app leaves.
    expect(await tester.binding.handlePopRoute(), isFalse);
    await unmountApp(tester);
  });

  testWidgets('Back never climbs past the level the page was opened at', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/probe');
    final a = await h.addFolder('Music', volume: _home, root: '/home/u/Music');
    // "X" holds no file and one subfolder: a link of a chain.
    await addLibraryTrack(h.db, source: a.sourceId, locator: 'X/Y/1.flac');
    await addLibraryTrack(h.db, source: a.sourceId, locator: 'X/Y/Z/2.flac');
    await addLibraryTrack(h.db, source: a.sourceId, locator: 'top.flac');
    await h.settle(tester);
    h.router.push(_at(a, 'X'));
    await tester.pumpAndSettle();
    await h.settle(tester, rounds: 4);
    await tester.tap(find.text('Y'));
    await h.settle(tester, rounds: 4);
    expect(h.location, _at(a, 'X/Y'));
    await tester.binding.handlePopRoute();
    await h.settle(tester, rounds: 4);
    expect(h.location, _at(a, 'X'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(h.location, '/probe');
    await unmountApp(tester);
  });

  testWidgets('with the filter open Back closes it before climbing', (
    tester,
  ) async {
    final (h, folder) = await _single(tester);
    await tester.tap(find.text('Album A'));
    await h.settle(tester, rounds: 4);
    expect(h.location, _at(folder, 'Album A'));
    await tester.tap(byIconButton('Filter'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await h.settle(tester, rounds: 4);
    expect(find.byType(TextField), findsNothing);
    expect(h.location, _at(folder, 'Album A'));
    await tester.binding.handlePopRoute();
    await h.settle(tester, rounds: 4);
    expect(h.location, '/library/folders');
    await unmountApp(tester);
  });

  testWidgets('a mobile folder row has its menu button and no chevron', (
    tester,
  ) async {
    await _single(tester);
    final tile = find.byType(FolderTile).first;
    expect(
      find.descendant(of: tile, matching: byIconButton('More options')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile, matching: find.byIcon(KIcons.chevronRight)),
      findsNothing,
    );
    await unmountApp(tester);
  });

  // These short folder menus show Exclude directly.
  Future<void> openFolderMenu(WidgetTester tester, String rowTitle) async {
    final rows = tester.widgetList<FolderTile>(find.byType(FolderTile));
    final i = rows.toList().indexWhere((r) => r.title.contains(rowTitle));
    await tester.tap(
      find
          .descendant(
            of: find.byType(FolderTile).at(i),
            matching: byIconButton('More options'),
          )
          .first,
    );
    await pumpMenu(tester);
    expect(find.text('Advanced'), findsNothing);
  }

  testWidgets('a chain row\'s menu excludes the first folder of the chain', (
    tester,
  ) async {
    await _single(tester);
    await openFolderMenu(tester, 'V-Pop');
    expect(find.text('Exclude “V-Pop” from library'), findsOneWidget);
    expect(find.textContaining('Exclude “Deep”'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('a plain row\'s menu has the unnamed exclude row', (
    tester,
  ) async {
    await _single(tester);
    await openFolderMenu(tester, 'Album A');
    expect(find.text('Exclude from library'), findsOneWidget);
    expect(find.textContaining('Exclude “'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('play on a tree folder row sends the folder with subfolders', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final (h, folder) = await _single(tester, playback: playback);
    final rows = tester.widgetList<FolderTile>(find.byType(FolderTile));
    final vpop = rows.toList().indexWhere((r) => r.title.contains('V-Pop'));
    expect(playback.calls, isEmpty);
    await tester.tap(
      find
          .descendant(
            of: find.byType(FolderTile),
            matching: byIconButton('Play'),
          )
          .at(vpop),
    );
    await pumpUntil(
      tester,
      () => playback.calls.isNotEmpty,
      what: 'play request',
    );
    await settleIo(tester, rounds: 1); // a duplicate play would land here
    final call = playback.calls.single as PlayTracksCall;
    expect(call.tracks.length, 2);
    // The merged chain "V-Pop › Singles › Deep" plays as its page's Play does:
    // the end folder's own name.
    expect(
      call.context,
      folderPlayContext(folder.sourceUid, 'V-Pop/Singles/Deep', 'Deep'),
    );
    expect(
      call.tracks,
      await songIds(
        h.db,
        folderPlayScope(folder.sourceId, 'V-Pop/Singles/Deep'),
        SortOrder.by(SortCriterion.title),
        '',
      ),
    );
    await unmountApp(tester);
  });

  testWidgets('play on a flat row sends the folder\'s own songs only', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final (h, folder) = await _single(tester, playback: playback);
    await tester.tap(byIconButton('Flat list'));
    await h.settle(tester, rounds: 2);
    final rows = tester.widgetList<FolderTile>(find.byType(FolderTile));
    final root = rows.toList().indexWhere((r) => r.title == 'Music');
    expect(playback.calls, isEmpty);
    await tester.tap(byIconButton('Play').at(root));
    await pumpUntil(
      tester,
      () => playback.calls.isNotEmpty,
      what: 'play request',
    );
    await settleIo(tester, rounds: 1); // a duplicate play would land here
    final call = playback.calls.single as PlayTracksCall;
    // Only loose.flac sits directly in Music; the tree view would send 5.
    expect(call.tracks.length, 1);
    expect(
      call.tracks,
      await songIds(
        h.db,
        folderPlayScope(folder.sourceId, '', flat: true),
        SortOrder.by(SortCriterion.title),
        '',
      ),
    );
    expect(call.context, folderPlayContext(folder.sourceUid, '', 'Music'));
    await unmountApp(tester);
  });

  testWidgets('a music folder with no songs has a disabled play button', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/folders');
    final full = await h.addFolder('Full', volume: _home, root: '/home/u/Full');
    await h.addFolder('Empty', volume: _home, root: '/home/u/Empty');
    await addLibraryTrack(h.db, source: full.sourceId, locator: 'a.flac');
    await h.settle(tester, rounds: 3);
    final cards = {
      for (final c in tester.widgetList<KMediaCard>(find.byType(KMediaCard)))
        c.title: c.actionEnabled,
    };
    expect(cards, {'Full': true, 'Empty': false});
    await unmountApp(tester);
  });

  testWidgets('desktop: the folder play button shows on hover only', (
    tester,
  ) async {
    await _single(tester, width: 1400);
    final tile = find.byType(FolderTile).first;
    final button = find.descendant(
      of: tile,
      matching: find.byIcon(KIcons.play),
    );
    expect(button, findsOneWidget);
    expect(button.hitTestable(), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(tile));
    await tester.pump(const Duration(milliseconds: 300));
    expect(button.hitTestable(), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('songs of a level follow the list\'s sort direction', (
    tester,
  ) async {
    final (h, folder) = await _single(tester);
    await tester.tap(find.text('Album A'));
    await h.settle(tester, rounds: 4);
    expect(h.songTitles(tester), ['01.flac', '02.flac']);

    await tester.tap(byIconButton('Reverse order'));
    await h.settle(tester, rounds: 4);
    expect(h.songTitles(tester), ['02.flac', '01.flac']);
    final reversedBar = h.container
        .read(libraryListViewsProvider)
        .of(BrowseList.folders)
        .sort;
    expect(
      tester.widget<FolderSongsHeader>(find.byType(FolderSongsHeader)).sort,
      folderSongSort(reversedBar),
    );
    expect(
      h.container.read(
        songIdsProvider((
          scope: SongScope.folder(folder.sourceId, 'Album A', direct: true),
          sort: SortOrder.by(SortCriterion.title),
          filter: '',
        )).exists,
      ),
      isFalse,
    );

    await h.container
        .read(libraryListViewsProvider.notifier)
        .setSort(
          BrowseList.folders,
          SortOrder.by(SortCriterion.trackCount, descending: true),
        );
    await h.settle(tester, rounds: 4);
    expect(h.songTitles(tester), ['02.flac', '01.flac']);
    expect(
      tester.widget<FolderSongsHeader>(find.byType(FolderSongsHeader)).sort,
      SortOrder.by(SortCriterion.title, descending: true),
    );
    await unmountApp(tester);
  });

  testWidgets('a folder opened from the flat list follows the direction too', (
    tester,
  ) async {
    final (h, folder) = await _single(tester);
    await tester.tap(byIconButton('Flat list'));
    await h.settle(tester, rounds: 2);
    await tester.tap(find.text('Album A'));
    await h.settle(tester, rounds: 4);
    expect(h.songTitles(tester), ['01.flac', '02.flac']);

    await tester.tap(byIconButton('Reverse order'));
    await h.settle(tester, rounds: 4);
    expect(h.songTitles(tester), ['02.flac', '01.flac']);
    expect(
      tester.widget<FolderSongsHeader>(find.byType(FolderSongsHeader)).sort,
      SortOrder.by(SortCriterion.title, descending: true),
    );
    expect(
      h.container.read(
        songIdsProvider((
          scope: SongScope.folder(folder.sourceId, 'Album A', direct: true),
          sort: SortOrder.by(SortCriterion.title),
          filter: '',
        )).exists,
      ),
      isFalse,
    );
    await unmountApp(tester);
  });

  testWidgets(
    'a folder\'s play button stays title ascending when the list is reversed',
    (tester) async {
      final playback = FakePlaybackCommands();
      final (h, folder) = await _single(tester, playback: playback);
      await tester.tap(byIconButton('Reverse order'));
      await h.settle(tester, rounds: 4);

      final rows = tester.widgetList<FolderTile>(find.byType(FolderTile));
      final albumA = rows.toList().indexWhere((r) => r.title == 'Album A');
      expect(albumA, isNonNegative);
      await tester.tap(
        find
            .descendant(
              of: find.byType(FolderTile),
              matching: byIconButton('Play'),
            )
            .at(albumA),
      );
      await pumpUntil(
        tester,
        () => playback.calls.isNotEmpty,
        what: 'play request',
      );
      await settleIo(tester, rounds: 1);
      final call = playback.calls.single as PlayTracksCall;
      expect(call.tracks, hasLength(2));
      expect(
        call.tracks,
        await songIds(
          h.db,
          folderPlayScope(folder.sourceId, 'Album A'),
          SortOrder.by(SortCriterion.title),
          '',
        ),
      );
      await unmountApp(tester);
    },
  );
}
