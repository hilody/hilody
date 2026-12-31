import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart'
    show DetailRead;
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/actions/online_save_playlist.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/rows/online_card_open.dart' show PlayCard;
import 'package:hilody/src/online/ui/rows/online_top_result_card.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import 'package:hilody_ui/hilody_ui.dart' show KMenuActionBar;

import '../../support/fake_playback_commands.dart';
import '../../support/icon_button_finders.dart';
import '../state/detail/detail_support.dart' show detailOk, listSection, song;
import '../state/browse/browse_test_support.dart' show settle;
import 'menus/menu_support.dart';
import 'menus/save_support.dart';
import 'online_ui_support.dart' show sourceId;
import 'results_test_support.dart' as results;

const _key = SearchListKey((installId: sourceId, query: 'q'));
const _pages = OnlineCapabilities(album: true, artist: true, playlist: true);

const _album = OnlineCard(
  kind: OnlineCardKind.album,
  id: 'after-hours',
  title: 'After Hours',
  artist: 'The Weeknd',
  webUrl: 'https://music.audius.co/the-weeknd/after-hours',
);
const _artist = OnlineCard(
  kind: OnlineCardKind.artist,
  id: 'the-weeknd',
  title: 'The Weeknd',
  webUrl: 'https://music.audius.co/the-weeknd',
);

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

Widget _card(OnlineCard card, {PlayCard? onPlay}) => Center(
  child: OnlineTopResultCard(card: card, listKey: _key, onPlay: onPlay),
);

Finder _label(String label) => find.bySemanticsLabel(label);

Future<void> _answer(
  WidgetTester tester,
  MenuRig rig,
  OnlineResult<DetailRead> answer, {
  int call = 0,
}) async {
  rig.client.details[call].answer(answer);
  await tester.runAsync(settle);
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, Finder button) async {
  await tester.tap(button);
  await tester.pump();
  await tester.runAsync(settle);
}

void main() {
  group('a track', () {
    testWidgets('Phát plays the card with its list; the card does too', (
      tester,
    ) async {
      final plays = <String>[];
      await MenuRig(capabilities: _pages)
          .pump(tester, _card(results.topSong, onPlay: (c) => plays.add(c.id)));
      await tester.tap(find.text(_en.onlinePlay));
      await tester.tap(find.text('Blinding Lights'));
      expect(plays, ['top', 'top']);
    });

    testWidgets('♥ writes the favourite and does not play', (tester) async {
      final plays = <String>[];
      final rig = MenuRig(capabilities: _pages);
      await rig.pump(
        tester,
        _card(results.topSong, onPlay: (c) => plays.add(c.id)),
      );
      await tester.tap(_label(_en.libraryFavoriteLabel));
      await tester.pumpAndSettle();
      expect(rig.writer.written, [
        ['top'],
      ]);
      expect(rig.favorites.calls, hasLength(1));
      expect(rig.favorites.calls.single.$1, [rig.writer.idOf('top')]);
      expect(rig.favorites.calls.single.$2, isTrue);
      expect(plays, isEmpty);
    });

    testWidgets('⋮ opens the song menu (with radio when the plugin has '
        'related)', (tester) async {
      final rig = MenuRig(
        capabilities: const OnlineCapabilities(related: true),
      );
      await rig.pump(tester, _card(results.topSong, onPlay: (_) {}));
      await tester.tap(_label(_en.libraryMenuMore));
      await settleMenu(tester);
      expect(byMenuAction(_en.libraryMenuAddToQueueEnd), findsOneWidget);
      expect(find.text(_en.libraryMenuAdvanced), findsNothing);
      expect(find.text(_en.onlineStartRadio), findsOneWidget);
    });
  });

  group('Phát of an album / artist', () {
    testWidgets('fetches the page once, plays it in order, not shuffled; '
        'a second press meanwhile starts nothing', (tester) async {
      final rig = MenuRig(capabilities: _pages);
      await rig.pump(tester, _card(_album));
      await _press(tester, find.text(_en.onlinePlay));
      await _press(tester, find.text(_en.onlinePlay));
      expect(rig.client.details, hasLength(1));
      expect(rig.client.details.single.role, 'album');
      expect(rig.client.details.single.id, 'after-hours');
      expect(rig.commands.calls, isEmpty);
      await _answer(tester, rig, detailOk(tracks: ['a', 'b']));
      final play = rig.commands.calls.whereType<PlayTracksCall>().single;
      expect(play.shuffle, isFalse);
      expect(play.startIndex, isNull);
      expect(play.context.kind, PlayContextKind.album);
      expect(play.context.label, 'After Hours · Audius');
      expect(rig.writer.written.single, ['a', 'b']);
      // Free again after the run ended.
      await _press(tester, find.text(_en.onlinePlay));
      expect(rig.client.details, hasLength(2));
    });

    testWidgets('an artist plays its rows, then its list sections', (
      tester,
    ) async {
      final rig = MenuRig(capabilities: _pages);
      await rig.pump(tester, _card(_artist));
      await _press(tester, find.text(_en.onlinePlay));
      expect(rig.client.details.single.role, 'artist');
      await _answer(
        tester,
        rig,
        detailOk(
          tracks: ['a'],
          sections: [
            listSection([song('s1'), song('a')]),
          ],
        ),
      );
      expect(rig.writer.written.single, ['a', 's1']);
    });

    testWidgets('a failed fetch says playback failed and frees the button', (
      tester,
    ) async {
      final rig = MenuRig(capabilities: _pages);
      await rig.pump(tester, _card(_album));
      await _press(tester, find.text(_en.onlinePlay));
      await _answer(
        tester,
        rig,
        const OnlineFailed(OnlineFailure(OnlineFailureKind.server)),
      );
      expect(find.text(_en.libraryPlayFailed), findsOneWidget);
      expect(rig.commands.calls, isEmpty);
      await _press(tester, find.text(_en.onlinePlay));
      expect(rig.client.details, hasLength(2));
    });

    testWidgets('leaving the page cancels the run and plays nothing', (
      tester,
    ) async {
      final rig = MenuRig(capabilities: _pages);
      final router = await rig.pump(
        tester,
        const Text('home'),
        routes: [
          GoRoute(
            path: '/page',
            builder: (_, _) => Scaffold(body: _card(_album)),
          ),
        ],
      );
      unawaited(router.push('/page'));
      await tester.pumpAndSettle();
      await _press(tester, find.text(_en.onlinePlay));
      final call = rig.client.details.single;
      expect(call.cancel.isCancelled, isFalse);
      router.pop();
      await tester.pumpAndSettle();
      expect(call.cancel.isCancelled, isTrue);
      await tester.runAsync(settle);
      expect(rig.commands.calls, isEmpty);
    });
  });

  group('⋮ of an album / artist', () {
    testWidgets('with a page: the card menu (play, shuffle, link, queue)', (
      tester,
    ) async {
      final rig = MenuRig(capabilities: _pages);
      await rig.pump(tester, _card(_album));
      await tester.tap(_label(_en.libraryMenuMore));
      await settleMenu(tester);
      // The card's own Phát button reads the same.
      expect(find.text(_en.libraryPlay), findsNWidgets(2));
      expect(find.text(_en.libraryShuffle), findsOneWidget);
      // Copy is under Advanced on a long card menu.
      expect(find.text(_en.libraryMenuAdvanced), findsOneWidget);
      expect(byMenuAction(_en.libraryMenuPlayNext), findsOneWidget);
    });

    testWidgets('without a page: copy and the link only, and copying works', (
      tester,
    ) async {
      final rig = MenuRig(capabilities: const OnlineCapabilities());
      await rig.pump(tester, _card(_album));
      await tester.tap(_label(_en.libraryMenuMore));
      await settleMenu(tester);
      expect(find.text(_en.libraryMenuAdvanced), findsNothing);
      expect(find.text(_en.libraryInfoOpenOn('Audius')), findsOneWidget);
      expect(find.byType(KMenuActionBar), findsNothing);
      for (final gone in [
        _en.libraryPlay,
        _en.libraryShuffle,
        _en.onlineSaveAsPlaylist,
      ]) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      await tester.tap(find.text(_en.libraryMenuCopy));
      await settleMenu(tester);
      await tester.tap(find.text(_album.webUrl!));
      await settleMenu(tester);
      expect(rig.clipboard, [_album.webUrl]);
    });
  });

  group('Thêm vào…', () {
    Future<(MenuRig, FakeSavePlaylist)> open(
      WidgetTester tester,
      OnlineCard card, {
      List<Override> extra = const [],
    }) async {
      final rig = MenuRig(capabilities: _pages);
      final saver = FakeSavePlaylist();
      await rig.pump(
        tester,
        _card(card),
        extra: [onlineSavePlaylistProvider.overrideWithValue(saver), ...extra],
      );
      await tester.tap(_label(_en.onlineAddTo));
      await settleMenu(tester);
      return (rig, saver);
    }

    testWidgets('opens the same sheet at once, named after the card, '
        'fetching nothing', (tester) async {
      final (rig, _) = await open(tester, _album);
      for (final t in [
        _en.onlineAddToQueue,
        _en.libraryMenuPlayNext,
        _en.onlineAddToPlaylist,
        _en.onlineSaveAsNewPlaylist,
      ]) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      // The card's title and the sheet's subtitle.
      expect(find.text('After Hours'), findsNWidgets(2));
      expect(rig.client.details, isEmpty);
      expect(rig.writer.written, isEmpty);
    });

    testWidgets('a row fetches the page then queues its tracks', (
      tester,
    ) async {
      final (rig, _) = await open(tester, _album);
      await tester.tap(find.text(_en.libraryMenuPlayNext));
      await tester.pump();
      await tester.runAsync(settle);
      expect(rig.client.details.single.id, 'after-hours');
      await _answer(tester, rig, detailOk(tracks: ['a', 'b']));
      expect(rig.writer.written.single, ['a', 'b']);
      expect(rig.commands.calls.whereType<PlayNextCall>(), hasLength(1));
    });

    testWidgets(
      '"Playlist của bạn…" fetches first, then writes the rows for its picker',
      (tester) async {
        final (rig, _) = await open(tester, _album);
        await tester.tap(find.text(_en.onlineAddToPlaylist));
        await tester.pump();
        await tester.runAsync(settle);
        expect(rig.client.details.single.id, 'after-hours');
        expect(rig.writer.written, isEmpty);
        await _answer(tester, rig, detailOk(tracks: ['a', 'b']));
        expect(rig.writer.written.single, ['a', 'b']);
      },
    );

    testWidgets('leaving the page cancels a row\'s fetch and writes nothing', (
      tester,
    ) async {
      final rig = MenuRig(capabilities: _pages);
      final router = await rig.pump(
        tester,
        const Text('home'),
        routes: [
          GoRoute(
            path: '/page',
            builder: (_, _) => Scaffold(body: _card(_album)),
          ),
        ],
      );
      unawaited(router.push('/page'));
      await tester.pumpAndSettle();
      await tester.tap(_label(_en.onlineAddTo));
      await settleMenu(tester);
      await tester.tap(find.text(_en.libraryMenuPlayNext));
      await tester.pump();
      await tester.runAsync(settle);
      final call = rig.client.details.single;
      expect(call.cancel.isCancelled, isFalse);
      router.pop();
      await tester.pumpAndSettle();
      expect(call.cancel.isCancelled, isTrue);
      await tester.runAsync(settle);
      expect(rig.writer.written, isEmpty);
      expect(rig.commands.calls, isEmpty);
    });

    testWidgets('a failed fetch says so and queues nothing', (tester) async {
      final (rig, _) = await open(tester, _album);
      await tester.tap(find.text(_en.onlineAddToQueue));
      await tester.pump();
      await tester.runAsync(settle);
      await _answer(
        tester,
        rig,
        const OnlineFailed(OnlineFailure(OnlineFailureKind.server)),
      );
      expect(find.text(_en.libraryMenuQueueFailed), findsOneWidget);
      expect(rig.commands.calls, isEmpty);
    });

    testWidgets('"Lưu thành playlist mới" saves an album at once', (
      tester,
    ) async {
      final (rig, saver) = await open(tester, _album);
      await tester.tap(find.text(_en.onlineSaveAsNewPlaylist));
      await tester.pump();
      await tester.runAsync(settle);
      await _answer(tester, rig, detailOk(tracks: ['a', 'b']));
      expect(saver.saved.single.ids, ['a', 'b']);
    });

    testWidgets('an artist saves in the page order: rows first, list '
        'sections as the tail', (tester) async {
      final (rig, saver) = await open(tester, _artist);
      await tester.tap(find.text(_en.onlineSaveAsNewPlaylist));
      await tester.pump();
      await tester.runAsync(settle);
      rig.client.details[0].answer(
        detailOk(
          tracks: ['a'],
          next: 'p2',
          sections: [
            listSection([song('s1'), song('a'), song('s2')]),
          ],
        ),
      );
      await tester.runAsync(settle);
      await tester.pump(const Duration(milliseconds: 400));
      // The dialog loads page 2; the section tracks come after it, as on the
      // artist page.
      rig.client.details[1].answer(detailOk(tracks: ['b']));
      await tester.runAsync(settle);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(saver.saved.single.ids, ['a', 'b', 's1', 's2']);
    });

    testWidgets('an artist with no rows saves its section tracks', (
      tester,
    ) async {
      final (rig, saver) = await open(tester, _artist);
      await tester.tap(find.text(_en.onlineSaveAsNewPlaylist));
      await tester.pump();
      await tester.runAsync(settle);
      await _answer(
        tester,
        rig,
        detailOk(
          sections: [
            listSection([song('s1')]),
          ],
        ),
      );
      expect(saver.saved.single.ids, ['s1']);
    });

    testWidgets('an empty answer says the save failed', (tester) async {
      final (rig, saver) = await open(tester, _album);
      await tester.tap(find.text(_en.onlineSaveAsNewPlaylist));
      await tester.pump();
      await tester.runAsync(settle);
      await _answer(tester, rig, detailOk());
      expect(find.text(_en.playlistSaveFailed), findsOneWidget);
      expect(saver.saved, isEmpty);
    });
  });
}
