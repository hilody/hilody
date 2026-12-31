import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/tables.dart' show SavedItemKind;
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/actions/online_save_playlist.dart';
import 'package:hilody/src/online/state/detail/detail_state.dart';
import 'package:hilody/src/online/ui/menus/online_add_to_menu.dart';
import 'package:hilody/src/online/ui/menus/online_page_menu.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;
import 'package:material_ui/material_ui.dart' show TextButton;

import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../../state/browse/browse_fixtures.dart' show browseKey;
import '../../state/detail/detail_support.dart'
    show albumKey, artistKey, detailOk, header, song;
import '../online_ui_support.dart' show sourceId;
import 'menu_support.dart';
import 'save_support.dart';

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

DetailLoaded _loaded(
  int rows, {
  List<PageSection> sections = const [],
  String? next,
}) => DetailLoaded(
  header: header,
  rows: [for (var i = 0; i < rows; i++) song('t$i')],
  sections: sections,
  next: next,
);

Future<void> _open(
  WidgetTester tester,
  MenuRig rig,
  FakeSavePlaylist saver,
  DetailLoaded loaded, {
  bool artist = false,
}) async {
  await rig.pump(
    tester,
    Builder(
      builder: (context) => TextButton(
        onPressed: () => unawaited(
          openOnlinePageMenu(
            context,
            detailKey: artist ? artistKey : albumKey,
            loaded: loaded,
            sourceName: 'Audius',
            onShuffle: () {},
          ),
        ),
        child: const Text('open'),
      ),
    ),
    extra: [onlineSavePlaylistProvider.overrideWithValue(saver)],
  );
  await tester.tap(find.text('open'));
  await settleMenu(tester);
}

void main() {
  testWidgets('the menu is headed by the page and has every row', (
    tester,
  ) async {
    await _open(tester, MenuRig(), FakeSavePlaylist(), _loaded(3));
    expect(find.text(_en.onlineAddTo), findsNothing);
    // The head, and what "Copy album name" copies.
    expect(find.text('After Hours'), findsNWidgets(2));
    for (final t in [
      _en.libraryMenuAddToLibrary,
      _en.onlineSaveAsNewPlaylist,
      _en.onlineSaveHint,
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    for (final t in [
      _en.libraryMenuPlayNext,
      _en.libraryMenuAddToQueueEnd,
      _en.libraryMenuAddToPlaylist,
    ]) {
      expect(byMenuAction(t), findsOneWidget, reason: t);
    }
    // Shuffle is what the page passed in; it passed no Play.
    expect(find.text(_en.libraryShuffle), findsOneWidget);
    expect(find.text(_en.libraryPlay), findsNothing);
  });

  testWidgets('opening it writes nothing; queue writes 500 cards in chunks '
      'of 200', (tester) async {
    final rig = MenuRig();
    await _open(tester, rig, FakeSavePlaylist(), _loaded(500));
    expect(rig.writer.written, isEmpty);
    await tester.tap(byMenuAction(_en.libraryMenuAddToQueueEnd));
    await settleMenu(tester);
    expect(rig.writer.written.map((w) => w.length), [200, 200, 100]);
    expect(rig.commands.calls.whereType<EnqueueCall>(), hasLength(1));
    expect(
      rig.commands.calls.whereType<EnqueueCall>().single.tracks,
      hasLength(500),
    );
  });

  testWidgets('play next queues the same cards after the current one', (
    tester,
  ) async {
    final rig = MenuRig();
    await _open(tester, rig, FakeSavePlaylist(), _loaded(3));
    await tester.tap(byMenuAction(_en.libraryMenuPlayNext));
    await settleMenu(tester);
    expect(rig.writer.written.single, ['t0', 't1', 't2']);
    expect(rig.commands.calls.whereType<PlayNextCall>(), hasLength(1));
  });

  testWidgets('an album leaves out the cards of its sections; an artist '
      'adds its list tracks', (tester) async {
    final sections = [
      PageSection(layout: SectionLayout.list, cards: [song('s1'), song('t0')]),
    ];
    final album = MenuRig();
    await _open(
      tester,
      album,
      FakeSavePlaylist(),
      _loaded(2, sections: sections),
    );
    await tester.tap(byMenuAction(_en.libraryMenuAddToQueueEnd));
    await settleMenu(tester);
    expect(album.writer.written.single, ['t0', 't1']);

    final artist = MenuRig();
    await _open(
      tester,
      artist,
      FakeSavePlaylist(),
      _loaded(2, sections: sections),
      artist: true,
    );
    await tester.tap(byMenuAction(_en.libraryMenuAddToQueueEnd));
    await settleMenu(tester);
    expect(artist.writer.written.single, ['t0', 't1', 's1']);
  });

  testWidgets('two quick taps on "save as new playlist" save once, and the '
      'page below stays open', (tester) async {
    final saver = FakeSavePlaylist();
    await _open(tester, MenuRig(), saver, _loaded(3));
    await tester.tap(find.text(_en.onlineSaveAsNewPlaylist));
    // The sheet is still animating away: its rows are still on screen.
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(
      find.text(_en.onlineSaveAsNewPlaylist),
      warnIfMissed: false,
    );
    await settleMenu(tester);
    expect(saver.saved, hasLength(1));
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a save for the page that is still running is not started '
      'twice', (tester) async {
    final saver = FakeSavePlaylist()..gate = Completer<void>();
    final rig = MenuRig();
    await _open(tester, rig, saver, _loaded(3));
    await tester.tap(find.text(_en.onlineSaveAsNewPlaylist));
    await settleMenu(tester);
    await tester.tap(find.text('open'));
    await settleMenu(tester);
    await tester.tap(find.text(_en.onlineSaveAsNewPlaylist));
    await settleMenu(tester);
    saver.gate!.complete();
    await settleMenu(tester);
    expect(saver.saved, hasLength(1));
  });

  testWidgets('save as new playlist with nothing left to page saves at once '
      'with an undo', (tester) async {
    final saver = FakeSavePlaylist();
    final rig = MenuRig();
    await _open(tester, rig, saver, _loaded(3));
    await tester.tap(find.text(_en.onlineSaveAsNewPlaylist));
    await settleMenu(tester);
    expect(saver.saved.single.title, 'After Hours');
    expect(saver.saved.single.ids, ['t0', 't1', 't2']);
    expect(rig.client.calls, isEmpty, reason: 'nothing to follow');
    expect(find.text(_en.onlineSaved('After Hours', 3)), findsOneWidget);
    await tester.tap(find.text(_en.libraryMenuUndo));
    await tester.pumpAndSettle();
    expect(saver.undone, hasLength(1));
    expect(saver.undone.single.uid, 'uid-1');
    expect(saver.undone.single.addedToLibrary, const [TrackId(1)]);
    expect(find.text(_en.onlineSaveUndone), findsOneWidget);
  });

  testWidgets('a failed undo says so', (tester) async {
    final saver = FakeSavePlaylist()..undoFails = true;
    await _open(tester, MenuRig(), saver, _loaded(2));
    await tester.tap(find.text(_en.onlineSaveAsNewPlaylist));
    await settleMenu(tester);
    await tester.tap(find.text(_en.libraryMenuUndo));
    await tester.pumpAndSettle();
    expect(find.text(_en.plScreensDeleteFailed), findsOneWidget);
    expect(saver.undone, isEmpty);
  });

  testWidgets('a save that fails says so and offers no undo', (tester) async {
    final saver = FakeSavePlaylist()..saveFails = true;
    await _open(tester, MenuRig(), saver, _loaded(2));
    await tester.tap(find.text(_en.onlineSaveAsNewPlaylist));
    await settleMenu(tester);
    expect(find.text(_en.playlistSaveFailed), findsOneWidget);
    expect(find.text(_en.libraryMenuUndo), findsNothing);
  });

  testWidgets('a page that stopped paging saves what it has at once', (
    tester,
  ) async {
    // `next` is cleared when paging stops (a cap, a repeated token).
    final saver = FakeSavePlaylist();
    final rig = MenuRig();
    await _open(tester, rig, saver, _loaded(4).copyWith(capped: true));
    await tester.tap(find.text(_en.onlineSaveAsNewPlaylist));
    await settleMenu(tester);
    expect(saver.saved.single.ids, hasLength(4));
    expect(rig.client.calls, isEmpty);
  });

  test('the browse key of the page matches the test plugin', () {
    expect(albumKey.browse, browseKey);
  });

  group('Library row', () {
    testWidgets('an artist page has no Library row', (tester) async {
      await _open(
        tester,
        MenuRig(),
        FakeSavePlaylist(),
        _loaded(3),
        artist: true,
      );
      expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);
      expect(byMenuAction(_en.libraryMenuAddToPlaylist), findsOneWidget);
    });

    testWidgets('a saved album offers to remove itself', (tester) async {
      final rig = MenuRig();
      rig.savedItems.saved.add((SavedItemKind.album, albumKey.id));
      await _open(tester, rig, FakeSavePlaylist(), _loaded(3));

      expect(find.text(_en.libraryMenuRemoveFromLibrary), findsOneWidget);
      expect(find.byIcon(KIcons.removeFromLibrary), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(_en.libraryMenuRemoveFromLibrary)).dy,
        lessThan(
          tester.getTopLeft(byMenuAction(_en.libraryMenuAddToPlaylist)).dy,
        ),
      );

      await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
      await settleMenu(tester);
      expect(rig.savedItems.unsaved, hasLength(1));
      expect(rig.savedItems.unsaved.single.remoteId, albumKey.id);
      expect(find.text(_en.libraryRemovedOne('After Hours')), findsOneWidget);
    });

    testWidgets(
      'unsaved album saves page rows and blocks a second tap while in flight',
      (tester) async {
        final rig = MenuRig();
        rig.writer.gate = Completer<void>();
        await _open(tester, rig, FakeSavePlaylist(), _loaded(3));
        expect(find.byIcon(KIcons.addToLibrary), findsOneWidget);

        await tester.tap(find.text(_en.libraryMenuAddToLibrary));
        await settleMenu(tester);

        await tester.tap(find.text('open'));
        await settleMenu(tester);
        await tester.tap(find.text(_en.libraryMenuAddToLibrary));
        await settleMenu(tester);

        rig.writer.gate!.complete();
        await settleMenu(tester);
        expect(rig.writer.savedItems, hasLength(1));
        expect(rig.writer.savedItems.single.ids, ['t0', 't1', 't2']);
        expect(rig.writer.savedItems.single.complete, isTrue);
        expect(find.text(_en.libraryAddedManyToLibrary(3)), findsOneWidget);
      },
    );

    testWidgets(
      'openOnlineCardAddToMenu shows Library for album card (unsaved/saved) and not artist',
      (tester) async {
        const album = OnlineCard(
          kind: OnlineCardKind.album,
          id: 'alb-card',
          title: 'After Hours',
          artist: 'The Weeknd',
        );
        final rig = MenuRig();
        await rig.pump(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => unawaited(
                openOnlineCardAddToMenu(
                  context,
                  card: album,
                  installId: sourceId,
                ),
              ),
              child: const Text('open-card'),
            ),
          ),
        );
        await tester.tap(find.text('open-card'));
        await settleMenu(tester);
        expect(find.text(_en.onlineAddToLibrary), findsOneWidget);
        expect(find.text(_en.onlineAddToLibrarySavedHint), findsNothing);

        await tester.tap(find.text(_en.onlineAddToLibrary));
        await tester.pump();
        rig.client.details.single.answer(detailOk(tracks: ['x', 'y']));
        await tester.pumpAndSettle();
        expect(rig.writer.savedItems.single.ids, ['x', 'y']);

        // Saved state shows saved hint.
        rig.savedItems.saved.add((SavedItemKind.album, album.id));
        await tester.tap(find.text('open-card'));
        await settleMenu(tester);
        expect(find.text(_en.onlineAddToLibrary), findsOneWidget);
        expect(find.text(_en.onlineAddToLibrarySavedHint), findsOneWidget);

        // Artist card has no Library row.
        const artist = OnlineCard(
          kind: OnlineCardKind.artist,
          id: 'ar-card',
          title: 'The Weeknd',
        );
        final artistRig = MenuRig();
        await artistRig.pump(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => unawaited(
                openOnlineCardAddToMenu(
                  context,
                  card: artist,
                  installId: sourceId,
                ),
              ),
              child: const Text('open-artist'),
            ),
          ),
        );
        await tester.tap(find.text('open-artist'));
        await settleMenu(tester);
        expect(find.text(_en.onlineAddToLibrary), findsNothing);
      },
    );
  });
}
