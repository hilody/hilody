import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/tables.dart' show SavedItemKind;
import 'package:hilody/src/library/state/play/play_requests.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/actions/online_save_playlist.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';

import '../../../support/icon_button_finders.dart';
import '../../state/browse/browse_test_support.dart' show settle;
import '../../state/detail/detail_support.dart' show detailOk;
import '../../../support/fake_playback_commands.dart';
import '../online_ui_support.dart' show sourceId;
import 'menu_support.dart';
import 'save_support.dart';

const _listKey = SearchListKey((installId: sourceId, query: 'q'));

const _playlist = OnlineCard(
  kind: OnlineCardKind.playlist,
  id: 'top-hits',
  title: "Today's Top Hits",
  artist: 'Spotify',
  webUrl: 'https://music.audius.co/spotify/playlist/top-hits',
);

const _caps = OnlineCapabilities(album: true, artist: true, playlist: true);

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

Widget _tile() => const Center(
  child: SizedBox(
    width: 180,
    height: 260,
    child: OnlineCardTile(card: _playlist, listKey: _listKey),
  ),
);

Future<void> _openMenu(WidgetTester tester) async {
  await tester.longPress(find.text(_playlist.title));
  await settleMenu(tester);
}

Future<(MenuRig, FakeSavePlaylist)> _pump(
  WidgetTester tester, {
  Widget? host,
}) async {
  final rig = MenuRig(capabilities: _caps);
  final saver = FakeSavePlaylist();
  await rig.pump(
    tester,
    host ?? _tile(),
    extra: [onlineSavePlaylistProvider.overrideWithValue(saver)],
  );
  return (rig, saver);
}

void main() {
  testWidgets('a playlist card opens a menu: source in its header, play, '
      'shuffle, save, copy and the bar', (tester) async {
    final (rig, _) = await _pump(tester);
    await _openMenu(tester);
    expect(find.text('Audius'), findsOneWidget);
    expect(find.text(_en.libraryPlay), findsOneWidget);
    expect(find.text(_en.libraryShuffle), findsOneWidget);
    expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
    expect(find.text(_en.onlineSaveAsPlaylist), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(_en.libraryMenuAddToLibrary)).dy,
      lessThan(tester.getTopLeft(find.text(_en.onlineSaveAsPlaylist)).dy),
    );
    // Six rows: Copy and Open on source are under Advanced.
    expect(find.text(_en.libraryMenuCopy), findsNothing);
    expect(find.text(_en.libraryMenuAdvanced), findsOneWidget);
    expect(byMenuAction(_en.libraryMenuPlayNext), findsOneWidget);
    expect(byMenuAction(_en.libraryMenuAddToQueueEnd), findsOneWidget);
    expect(byMenuAction(_en.libraryMenuAddToPlaylist), findsOneWidget);
    expect(rig.client.details, isEmpty, reason: 'nothing runs until chosen');
    expect(rig.writer.written, isEmpty);
  });

  testWidgets(
    'a plugin without the playlist page keeps only the link in the menu',
    (tester) async {
      final rig = MenuRig();
      await rig.pump(tester, _tile());
      await tester.longPress(find.text(_playlist.title));
      await settleMenu(tester);
      expect(find.text(_en.libraryShuffle), findsNothing);
      expect(find.text(_en.libraryMenuCopy), findsOneWidget);
    },
  );

  testWidgets('a playlist row in a list has the same menu', (tester) async {
    final (_, _) = await _pump(
      tester,
      host: const OnlineCardRow(card: _playlist, listKey: _listKey),
    );
    await _openMenu(tester);
    expect(find.text(_en.onlineSaveAsPlaylist), findsOneWidget);
  });

  group('Phát', () {
    testWidgets('runs the playlist script once, then plays its tracks', (
      tester,
    ) async {
      final (rig, _) = await _pump(tester);
      await _openMenu(tester);
      await tester.tap(find.text(_en.libraryPlay));
      await tester.pump();
      await tester.runAsync(settle);
      expect(rig.client.details.single.role, 'playlist');
      expect(rig.client.details.single.id, 'top-hits');
      rig.client.details.single.answer(detailOk(tracks: ['a', 'b']));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(rig.writer.written.single, ['a', 'b']);
      expect(rig.commands.calls.whereType<PlayTracksCall>(), hasLength(1));
    });

    testWidgets('a play started meanwhile wins: no second play', (
      tester,
    ) async {
      final (rig, _) = await _pump(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(OnlineCardTile)),
      );
      await _openMenu(tester);
      await tester.tap(find.text(_en.libraryPlay));
      await tester.pump();
      await tester.runAsync(settle);
      container.read(playRequestsProvider.notifier).begin();
      rig.client.details.single.answer(detailOk(tracks: ['a']));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(rig.commands.calls, isEmpty);
      expect(rig.writer.written, isEmpty);
    });
  });

  group('Lưu thành playlist', () {
    Future<(MenuRig, FakeSavePlaylist)> open(WidgetTester tester) async {
      final r = await _pump(tester);
      await _openMenu(tester);
      await tester.tap(find.text(_en.onlineSaveAsPlaylist));
      await tester.pump();
      return r;
    }

    testWidgets('one playlist run, saved at once without a next page', (
      tester,
    ) async {
      final (rig, saver) = await open(tester);
      expect(rig.client.details.single.role, 'playlist');
      rig.client.details.single.answer(detailOk(tracks: ['a', 'b']));
      await tester.pumpAndSettle();
      expect(saver.saved.single.ids, ['a', 'b']);
      expect(find.text(_en.onlineSaved('After Hours', 2)), findsOneWidget);
    });

    testWidgets('a next page opens the paged dialog seeded with the first '
        'answer', (tester) async {
      final (rig, saver) = await open(tester);
      rig.client.details.single.answer(
        detailOk(tracks: ['a', 'b'], next: 'p2'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(_en.onlineSaveAsNewPlaylist), findsOneWidget);
      expect(find.text(_en.onlineSaveProgressUnknown(2)), findsOneWidget);
      expect(rig.client.details.last.role, 'playlist');
      expect(rig.client.details.last.next, 'p2');
      expect(saver.saved, isEmpty, reason: 'nothing is written yet');
    });

    testWidgets('cancel the paged save dialog writes nothing', (tester) async {
      final (rig, saver) = await open(tester);
      rig.client.details.single.answer(
        detailOk(tracks: ['a', 'b'], next: 'p2'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text(_en.onlineSaveCancel));
      await tester.pumpAndSettle();
      expect(rig.client.details.last.cancel.isCancelled, isTrue);
      expect(saver.saved, isEmpty);
      expect(rig.writer.written, isEmpty);
      expect(find.text(_en.onlineSaveCancelled), findsOneWidget);
    });

    testWidgets('a failed run says it could not save and writes nothing', (
      tester,
    ) async {
      final (rig, saver) = await open(tester);
      rig.client.details.single.answer(detailOk());
      await tester.pumpAndSettle();
      expect(find.text(_en.playlistSaveFailed), findsOneWidget);
      expect(saver.saved, isEmpty);
      expect(rig.writer.written, isEmpty);
    });
  });

  testWidgets('the bar loads the playlist and queues its first page', (
    tester,
  ) async {
    final (rig, _) = await _pump(tester);
    await _openMenu(tester);
    await tester.tap(byMenuAction(_en.libraryMenuPlayNext));
    await tester.pump();
    await tester.runAsync(settle);
    expect(rig.client.details.single.role, 'playlist');
    rig.client.details.single.answer(detailOk(tracks: ['a', 'b', 'c']));
    await tester.runAsync(settle);
    await tester.pumpAndSettle();
    expect(rig.writer.written.single, ['a', 'b', 'c']);
    expect(
      rig.commands.calls.whereType<PlayNextCall>().single.tracks,
      hasLength(3),
    );
  });

  group('Thêm / Bỏ khỏi thư viện (playlist card)', () {
    testWidgets('saved playlist shows Remove from library and un-saves', (
      tester,
    ) async {
      final (rig, _) = await _pump(tester);
      rig.savedItems.saved.add((SavedItemKind.playlistRemote, _playlist.id));
      await _openMenu(tester);
      expect(find.text(_en.libraryMenuRemoveFromLibrary), findsOneWidget);
      expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);

      await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
      await tester.pumpAndSettle();
      expect(rig.savedItems.unsaved.single.kind, SavedItemKind.playlistRemote);
      expect(rig.savedItems.unsaved.single.remoteId, _playlist.id);
      expect(find.text(_en.libraryRemovedOne(_playlist.title)), findsOneWidget);
    });

    testWidgets('single-page playlist saves immediately to library', (
      tester,
    ) async {
      final (rig, _) = await _pump(tester);
      await _openMenu(tester);
      await tester.tap(find.text(_en.libraryMenuAddToLibrary));
      await tester.pump();
      expect(rig.client.details.single.role, 'playlist');
      rig.client.details.single.answer(detailOk(tracks: ['a', 'b']));
      await tester.pumpAndSettle();
      expect(rig.writer.savedItems.single.kind, SavedItemKind.playlistRemote);
      expect(rig.writer.savedItems.single.ids, ['a', 'b']);
      expect(rig.writer.savedItems.single.complete, isTrue);
      expect(find.text(_en.libraryAddedManyToLibrary(2)), findsOneWidget);
    });

    testWidgets('an owner given only as a list of names is shown and saved', (
      tester,
    ) async {
      const card = OnlineCard(
        kind: OnlineCardKind.playlist,
        id: 'duets',
        title: 'Duets',
        artists: [
          CardRef(name: 'Dua Lipa'),
          CardRef(name: 'Elton John'),
        ],
      );
      const owner = 'Dua Lipa, Elton John';
      final (rig, _) = await _pump(
        tester,
        host: const Center(
          child: SizedBox(
            width: 180,
            height: 260,
            child: OnlineCardTile(card: card, listKey: _listKey),
          ),
        ),
      );
      await tester.longPress(find.text(card.title));
      await settleMenu(tester);
      // The card behind the menu, and the header of the menu.
      expect(find.text(owner), findsNWidgets(2));

      await tester.tap(find.text(_en.libraryMenuAddToLibrary));
      await tester.pump();
      rig.client.details.single.answer(detailOk(tracks: ['a'], head: false));
      await tester.pumpAndSettle();
      expect(rig.writer.savedItems.single.snapshot.artistLine, owner);
    });

    testWidgets('paged playlist opens Add to library dialog, loads and saves', (
      tester,
    ) async {
      final (rig, _) = await _pump(tester);
      await _openMenu(tester);
      await tester.tap(find.text(_en.libraryMenuAddToLibrary));
      await tester.pump();
      rig.client.details.single.answer(
        detailOk(tracks: ['a', 'b'], next: 'p2'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
      expect(
        find.text(_en.onlineAddToLibraryBody('After Hours', 'Audius')),
        findsOneWidget,
      );
      expect(rig.writer.savedItems, isEmpty);

      rig.client.details.last.answer(detailOk(tracks: ['c']));
      await tester.pumpAndSettle();
      expect(rig.writer.savedItems.single.ids, ['a', 'b', 'c']);
      expect(rig.writer.savedItems.single.complete, isTrue);
      expect(
        find.text(_en.libraryAddedPagedToLibrary(3, 'After Hours')),
        findsOneWidget,
      );
    });

    testWidgets('cancelling paged library dialog writes nothing', (
      tester,
    ) async {
      final (rig, _) = await _pump(tester);
      await _openMenu(tester);
      await tester.tap(find.text(_en.libraryMenuAddToLibrary));
      await tester.pump();
      rig.client.details.single.answer(
        detailOk(tracks: ['a', 'b'], next: 'p2'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text(_en.onlineSaveCancel));
      await tester.pumpAndSettle();
      expect(rig.writer.savedItems, isEmpty);
      expect(find.text(_en.onlineAddToLibraryCancelled), findsOneWidget);
    });
  });
}
