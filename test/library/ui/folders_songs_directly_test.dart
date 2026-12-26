import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/library/ui/folders/folder_slivers.dart';
import 'package:hilody/src/library/ui/folders/folder_tile.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import '../../support/cloud_kinds.dart';
import '../../support/fake_playback_commands.dart';
import '../../support/icon_button_finders.dart';
import '../browse/support/library_fixture.dart';
import 'menus/menu_pump.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

void main() {
  testWidgets('a folder of songs behind ids lists and plays them', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final h = await pumpLibrary(
      tester,
      initial: '/library/folders',
      playback: playback,
      registry: thirdCloudRegistry(scans: true, songsDirectly: true),
    );
    final source = await addSource(
      h.db,
      kind: 'fake-cloud',
      uid: 'c',
      name: 'Account',
    );
    await addRemoteLibraryFolder(h.db, source, '100', 'News', 1);
    for (final locator in ['100/1/a.mp3', '100/2/b.mp3']) {
      await addLibraryTrack(
        h.db,
        source: source,
        locator: locator,
        title: locator.split('/').last,
      );
    }
    await h.settle(tester);

    Future<void> expectPlaysBoth(int calls) async {
      await pumpUntil(
        tester,
        () => playback.calls.length == calls,
        what: 'play request',
      );
      expect((playback.calls.last as PlayTracksCall).tracks, hasLength(2));
    }

    // The only root of the account opens at the top.
    expect(find.text('Songs in this folder · 2'), findsOneWidget);
    expect(h.songTitles(tester), ['a.mp3', 'b.mp3']);

    await tester.tap(byIconButton('Flat list'));
    await h.settle(tester, rounds: 2);
    expect(find.byType(FolderTile), findsOneWidget);
    await tester.tap(byIconButton('Play'));
    await expectPlaysBoth(1);

    // The folder's menu counts the same songs.
    await tester.tap(
      find.descendant(
        of: find.byType(FolderTile),
        matching: byIconButton('More options'),
      ),
    );
    await pumpMenu(tester);
    expect(find.textContaining('2 songs •'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await pumpMenu(tester);

    await tester.tap(find.byType(FolderTile));
    await h.settle(tester, rounds: 3);
    expect(h.songTitles(tester), ['a.mp3', 'b.mp3']);
    expect(
      tester.widget<FolderSongsHeader>(find.byType(FolderSongsHeader)).pathLine,
      'Account/News',
    );
    expect(find.textContaining('100'), findsNothing);

    // "Go to" of a song, from the list of all songs: the folder by its name.
    h.router.go('/library/songs');
    await h.settle(tester, rounds: 3);
    await tester.tap(byIconButton('More options').first);
    await pumpMenu(tester);
    // The only place the song can go to is named on the menu itself.
    expect(find.textContaining('News'), findsOneWidget);
    expect(find.textContaining('100'), findsNothing);
    await unmountApp(tester);
  });
}
