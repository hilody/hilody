import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/browse/song_sections_query.dart';
import 'package:hilody/src/library/domain/browse/list_view_prefs.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/state/browse/list_prefs_providers.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/ui/folders/folder_locations.dart';
import 'package:hilody/src/library/ui/folders/folder_slivers.dart';
import 'package:hilody/src/library/ui/folders/folder_tile.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

const _home = StorageVolume(root: '/home/u', kind: StorageVolumeKind.home);

/// `Music` with `compactFoldersProvider` off:
///   Album A/01.flac, Album A/02.flac
///   V-Pop/Singles/Deep/a.flac, V-Pop/Singles/Deep/b.flac
///   loose.flac
Future<(LibraryHarness, MusicFolder)> _single(
  WidgetTester tester, {
  double width = 390,
  List<Override> overrides = const [],
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/folders',
    width: width,
    height: width > 1000 ? 800 : 844,
    overrides: overrides,
  );
  await h.container.read(compactFoldersProvider.notifier).set(false);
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

Future<void> _filter(
  WidgetTester tester,
  LibraryHarness h,
  String text, {
  bool settle = true,
}) async {
  if (find.byType(TextField).evaluate().isEmpty) {
    await tester.tap(byIconButton('Filter'));
    await tester.pump();
  }
  await tester.enterText(find.byType(TextField), text);
  await tester.pump(const Duration(milliseconds: 300));
  if (settle) await h.settle(tester, rounds: 4);
}

String _fieldText(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;

/// Overrides [songIdsProvider] so any key whose filter matches [isHeld] stays
/// loading until [release] is completed, while all other keys forward
/// [songListDataProvider] normally.
Override _holdSongIdsOverride({
  required bool Function(String filter) isHeld,
  Completer<void>? release,
}) => songIdsProvider.overrideWith((ref, key) {
  final out = StreamController<List<TrackId>>();
  List<TrackId>? pending;
  var held = isHeld(key.filter);
  if (held && release != null) {
    unawaited(
      release.future.then((_) {
        held = false;
        if (!out.isClosed && pending != null) out.add(pending!);
      }),
    );
  }
  ref.listen<AsyncValue<SongListData>>(songListDataProvider(key), (_, next) {
    if (out.isClosed) return;
    if (next case AsyncData(:final value)) {
      if (held) {
        pending = value.ids;
      } else {
        out.add(value.ids);
      }
    }
  }, fireImmediately: true);
  ref.onDispose(out.close);
  return out.stream;
});

void main() {
  testWidgets('a level move clears the filter, field stays open', (
    tester,
  ) async {
    final (h, _) = await _single(tester);
    await _filter(tester, h, 'album');
    expect(find.text('Album A'), findsOneWidget);

    await tester.tap(find.text('Album A'));
    await h.settle(tester, rounds: 4);
    expect(find.byType(TextField), findsOneWidget);
    expect(_fieldText(tester), '');
    expect(h.songTitles(tester), ['01.flac', '02.flac']);
    expect(
      find.text('No folders or songs in this folder match.'),
      findsNothing,
    );

    await _filter(tester, h, '01');
    expect(h.songTitles(tester), ['01.flac']);
    await tester.tap(find.byType(KFolderHeader));
    await h.settle(tester, rounds: 4);
    expect(find.byType(TextField), findsOneWidget);
    expect(_fieldText(tester), '');
    await unmountApp(tester);
  });

  testWidgets('counts (mobile 390)', (tester) async {
    final (h, _) = await _single(tester);
    expect(find.text('2 folders · 1 song'), findsOneWidget);

    await _filter(tester, h, 'album');
    expect(find.text('1 / 2 folders · 0 / 1 songs'), findsOneWidget);
    expect(find.text('2 folders · 1 song'), findsNothing);

    await _filter(tester, h, '');
    expect(find.text('2 folders · 1 song'), findsOneWidget);
    expect(find.text('1 / 2 folders · 0 / 1 songs'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('zero total dropped', (tester) async {
    final (h, _) = await _single(tester);
    await tester.tap(find.text('Album A'));
    await h.settle(tester, rounds: 4);

    await _filter(tester, h, '01');
    expect(find.text('1 / 2 songs'), findsOneWidget);
    expect(find.textContaining('folders'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('songs heading hidden when zero songs match', (tester) async {
    final (h, _) = await _single(tester);
    await _filter(tester, h, 'album');
    expect(find.textContaining('Songs in this folder'), findsNothing);
    expect(
      tester
          .getSize(find.byType(FolderSongsHeader, skipOffstage: false))
          .height,
      0,
    );

    await _filter(tester, h, 'loose');
    expect(find.text('Songs in this folder · 1'), findsOneWidget);

    await _filter(tester, h, '');
    await tester.tap(byIconButton('Flat list'));
    await h.settle(tester, rounds: 3);
    await tester.tap(find.text('Album A'));
    await h.settle(tester, rounds: 4);
    expect(find.text('~/Music/Album A'), findsOneWidget);
    expect(
      find.text('2 songs in this folder (not including subfolders)'),
      findsOneWidget,
    );

    await _filter(tester, h, 'zzz');
    expect(find.text('~/Music/Album A'), findsOneWidget);
    expect(find.textContaining('songs in this folder'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('partial match has no button (both halves)', (tester) async {
    final (h, _) = await _single(tester);
    await _filter(tester, h, 'album');
    expect(find.text('Album A'), findsOneWidget);
    expect(find.text('Search all folders'), findsNothing);
    expect(
      find.text('No folders or songs in this folder match.'),
      findsNothing,
    );

    await _filter(tester, h, 'loose');
    expect(h.songTitles(tester), ['loose.flac']);
    expect(find.text('Search all folders'), findsNothing);
    expect(
      find.text('No folders or songs in this folder match.'),
      findsNothing,
    );
    await unmountApp(tester);
  });

  testWidgets(
    'nothing matches shows text and button; button keeps the filter in the flat list',
    (tester) async {
      final (h, _) = await _single(tester);
      await tester.tap(find.text('V-Pop'));
      await h.settle(tester, rounds: 4);
      expect(h.location, isNot(FolderLocation.top.path));

      await _filter(tester, h, 'deep');
      expect(
        find.text('No folders or songs in this folder match.'),
        findsOneWidget,
      );
      expect(find.text('Search all folders'), findsOneWidget);

      await tester.tap(find.text('Search all folders'));
      await h.settle(tester, rounds: 4);
      expect(h.location, FolderLocation.top.path);
      expect(
        h.container.read(libraryListViewsProvider).folderView,
        FolderView.flat,
      );
      expect(find.byType(TextField), findsOneWidget);
      expect(_fieldText(tester), 'deep');
      expect(find.byType(FolderTile), findsOneWidget);
      expect(find.text('Deep'), findsOneWidget);
      expect(find.text('1 / 3 folders'), findsOneWidget);

      await tester.tap(find.text('Deep'));
      await h.settle(tester, rounds: 4);
      expect(h.songTitles(tester), ['a.flac', 'b.flac']);
      expect(find.byType(TextField), findsOneWidget);
      expect(_fieldText(tester), '');
      await unmountApp(tester);
    },
  );

  testWidgets('the Tree/Flat view switch keeps the filter text', (
    tester,
  ) async {
    final (h, _) = await _single(tester);
    await tester.tap(find.text('V-Pop'));
    await h.settle(tester, rounds: 4);
    await _filter(tester, h, 'deep');

    await tester.tap(byIconButton('Flat list'));
    await h.settle(tester, rounds: 4);
    expect(h.location, FolderLocation.top.path);
    expect(_fieldText(tester), 'deep');
    expect(find.text('Deep'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('flat list no match', (tester) async {
    final (h, _) = await _single(tester);
    await tester.tap(byIconButton('Flat list'));
    await h.settle(tester, rounds: 3);

    await _filter(tester, h, 'zzz');
    expect(find.text('No folders match.'), findsOneWidget);
    expect(find.text('Search all folders'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('roots: count and no match', (tester) async {
    final h = await pumpLibrary(tester, initial: '/library/folders');
    final music = await h.addFolder(
      'Music',
      volume: _home,
      root: '/home/u/Music',
    );
    final podcasts = await h.addFolder(
      'Podcasts',
      volume: _home,
      root: '/home/u/Podcasts',
    );
    await addLibraryTrack(
      h.db,
      source: music.sourceId,
      locator: 'a.flac',
      title: 'a.flac',
    );
    await addLibraryTrack(
      h.db,
      source: podcasts.sourceId,
      locator: 'b.flac',
      title: 'b.flac',
    );
    await h.settle(tester, rounds: 4);
    expect(find.text('2 music folders'), findsOneWidget);

    await _filter(tester, h, 'music');
    expect(find.text('1 / 2 music folders'), findsOneWidget);
    expect(find.text('No folders match.'), findsNothing);

    await _filter(tester, h, 'zzz');
    expect(find.text('0 / 2 music folders'), findsOneWidget);
    expect(find.text('No folders match.'), findsOneWidget);
    expect(find.text('Search all folders'), findsOneWidget);

    await tester.tap(find.text('Search all folders'));
    await h.settle(tester, rounds: 4);
    expect(
      h.container.read(libraryListViewsProvider).folderView,
      FolderView.flat,
    );
    expect(_fieldText(tester), 'zzz');
    expect(find.text('No folders match.'), findsOneWidget);
    expect(find.text('Search all folders'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('desktop count line (1280)', (tester) async {
    final (h, _) = await _single(tester, width: 1280);
    expect(find.text('~/Music'), findsOneWidget);
    expect(find.text('1 / 2 folders · 0 / 1 songs'), findsNothing);

    await _filter(tester, h, 'album');
    expect(find.text('1 / 2 folders · 0 / 1 songs'), findsOneWidget);
    expect(find.text('~/Music'), findsOneWidget);

    await _filter(tester, h, '');
    expect(find.text('1 / 2 folders · 0 / 1 songs'), findsNothing);
    expect(find.text('~/Music'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('no flicker while the next filter loads', (tester) async {
    var holdAlb = false;
    final (h, _) = await _single(
      tester,
      overrides: [_holdSongIdsOverride(isHeld: (f) => holdAlb && f == 'alb')],
    );
    await _filter(tester, h, 'al');
    expect(find.text('1 / 2 folders · 0 / 1 songs'), findsOneWidget);

    holdAlb = true;
    await _filter(tester, h, 'alb', settle: false);
    expect(find.text('2 folders · 1 song'), findsNothing);
    expect(find.text('1 / 2 folders · 0 / 1 songs'), findsOneWidget);
    await unmountApp(tester);

    holdAlb = false;
    final (hd, _) = await _single(
      tester,
      width: 1280,
      overrides: [_holdSongIdsOverride(isHeld: (f) => holdAlb && f == 'alb')],
    );
    await _filter(tester, hd, 'al');
    expect(find.text('1 / 2 folders · 0 / 1 songs'), findsOneWidget);

    holdAlb = true;
    await _filter(tester, hd, 'alb', settle: false);
    expect(find.text('1 / 2 folders · 0 / 1 songs'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('no empty state from a held count', (tester) async {
    final release = Completer<void>();
    final (h, _) = await _single(
      tester,
      overrides: [
        _holdSongIdsOverride(isHeld: (f) => f == 'loose', release: release),
      ],
    );
    await _filter(tester, h, 'zzz');
    expect(
      find.text('No folders or songs in this folder match.'),
      findsOneWidget,
    );

    await _filter(tester, h, 'loose', settle: false);
    expect(
      find.text('No folders or songs in this folder match.'),
      findsNothing,
    );

    release.complete();
    await h.settle(tester, rounds: 4);
    expect(
      find.text('No folders or songs in this folder match.'),
      findsNothing,
    );
    expect(h.songTitles(tester), ['loose.flac']);
    await unmountApp(tester);
  });

  testWidgets('200 % text (390) does not overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final (h, _) = await _single(tester);
    await _filter(tester, h, 'album');
    expect(find.text('1 / 2 folders · 0 / 1 songs'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _filter(tester, h, '');
    await tester.tap(find.text('V-Pop'));
    await h.settle(tester, rounds: 4);
    await _filter(tester, h, 'deep');
    expect(
      find.text('No folders or songs in this folder match.'),
      findsOneWidget,
    );
    expect(find.text('Search all folders'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });
}
