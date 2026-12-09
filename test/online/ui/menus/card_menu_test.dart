import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/state/play/play_requests.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/library/ui/menus/more_button.dart';
import 'package:kanaru/src/online/ui/rows/online_card_tile.dart';
import 'package:kanaru/src/online/ui/rows/online_favorite_button.dart';
import 'package:kanaru/src/online/ui/rows/online_card_row.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import '../../state/browse/browse_fixtures.dart' show browseKey;
import '../../state/browse/browse_test_support.dart' show settle;
import '../../state/detail/detail_support.dart' show detailOk;
import '../online_ui_support.dart' show sourceId;
import '../../../support/fake_playback_commands.dart';
import 'menu_support.dart';

const _listKey = SearchListKey((installId: sourceId, query: 'q'));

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

Widget _tile(OnlineCard card) => Center(
  child: SizedBox(
    width: 180,
    height: 260,
    child: OnlineCardTile(card: card, listKey: _listKey),
  ),
);

Future<void> _openMenu(WidgetTester tester, OnlineCard card) async {
  await tester.longPress(find.text(card.title));
  await settleMenu(tester);
}

void main() {
  testWidgets('an album card opens a menu: source in its header, play, '
      'shuffle, link and the queue footer', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _tile(_album));
    await _openMenu(tester, _album);
    expect(find.text('Audius'), findsOneWidget);
    expect(find.text(_en.libraryPlay), findsOneWidget);
    expect(find.text(_en.libraryShuffle), findsOneWidget);
    expect(find.text(_en.onlineMenuCopyLink), findsOneWidget);
    expect(find.text(_en.libraryMenuPlayNext), findsOneWidget);
    expect(find.text(_en.libraryMenuAddToQueue), findsOneWidget);
    expect(find.textContaining('Ask AI'), findsNothing);
  });

  testWidgets('an album card offers to save it as a playlist; an artist card '
      'does not', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _tile(_album));
    await _openMenu(tester, _album);
    expect(find.text(_en.onlineSaveAsPlaylist), findsOneWidget);
    expect(find.text(_en.onlineSaveHint), findsOneWidget);
    expect(rig.client.details, isEmpty, reason: 'nothing runs until chosen');
    expect(rig.writer.written, isEmpty);

    final other = MenuRig();
    await other.pump(tester, _tile(_artist));
    await _openMenu(tester, _artist);
    expect(find.text(_en.onlineSaveAsPlaylist), findsNothing);
  });

  testWidgets('the menu header shows no subtitle when the card has no artist', (
    tester,
  ) async {
    const card = OnlineCard(
      kind: OnlineCardKind.album,
      id: 'dawn-fm',
      title: 'Dawn FM',
      subtitle: '2022 plugin subtitle',
    );
    final rig = MenuRig();
    await rig.pump(tester, _tile(card));
    await _openMenu(tester, card);
    expect(find.text('Audius'), findsOneWidget);
    // Only the card behind the menu shows it (line 2); the header does not.
    expect(find.text('2022 plugin subtitle'), findsOneWidget);
  });

  testWidgets('an artist card has no queue footer', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _tile(_artist));
    await _openMenu(tester, _artist);
    expect(find.text(_en.libraryPlay), findsOneWidget);
    expect(find.text(_en.libraryMenuPlayNext), findsNothing);
    expect(find.text(_en.libraryMenuAddToQueue), findsNothing);
  });

  testWidgets('right click opens it too', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _tile(_album));
    final mouse = await tester.startGesture(
      tester.getCenter(find.text(_album.title)),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await mouse.up();
    await settleMenu(tester);
    expect(find.text(_en.libraryShuffle), findsOneWidget);
  });

  testWidgets('a plugin with no album page gives the card no menu', (
    tester,
  ) async {
    final rig = MenuRig(capabilities: const OnlineCapabilities());
    await rig.pump(tester, _tile(_album));
    await tester.longPress(find.text(_album.title));
    await settleMenu(tester);
    expect(find.text(_en.libraryShuffle), findsNothing);
  });

  testWidgets('no link that passes the rule, no copy row', (tester) async {
    final rig = MenuRig(copyable: false);
    await rig.pump(tester, _tile(_album));
    await _openMenu(tester, _album);
    expect(find.text(_en.onlineMenuCopyLink), findsNothing);
    expect(find.text(_en.libraryInfoOpenOn('Audius')), findsNothing);
  });

  testWidgets('open on the source hands the link to the system', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(tester, _tile(_album));
    await _openMenu(tester, _album);
    await tester.tap(find.text(_en.libraryInfoOpenOn('Audius')));
    await settleMenu(tester);
    expect(rig.opener.opened, [Uri.parse(_album.webUrl!)]);
  });

  testWidgets('opening and closing the menu runs and writes nothing', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(tester, _tile(_album));
    await _openMenu(tester, _album);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(rig.client.details, isEmpty);
    expect(rig.writer.written, isEmpty);
    expect(rig.commands.calls, isEmpty);
  });

  testWidgets('copy link copies the link and says so', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _tile(_album));
    await _openMenu(tester, _album);
    await tester.tap(find.text(_en.onlineMenuCopyLink));
    await settleMenu(tester);
    expect(rig.clipboard, [_album.webUrl]);
    expect(find.text(_en.onlineMenuLinkCopied), findsOneWidget);
  });

  group('Phát and Phát ngẫu nhiên', () {
    testWidgets('fetch the album once, then play its tracks', (tester) async {
      final rig = MenuRig();
      await rig.pump(tester, _tile(_album));
      await _openMenu(tester, _album);
      await tester.tap(find.text(_en.libraryPlay));
      await tester.pump();
      await tester.runAsync(settle);
      expect(rig.client.details.single.role, 'album');
      expect(rig.client.details.single.id, 'after-hours');
      expect(rig.commands.calls, isEmpty);
      rig.client.details.single.answer(detailOk(tracks: ['a', 'b']));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(rig.writer.written.single, ['a', 'b']);
      expect(rig.commands.calls.whereType<PlayTracksCall>(), hasLength(1));
      // The queue is named after the album.
      final context = rig.commands.calls
          .whereType<PlayTracksCall>()
          .single
          .context;
      expect(context.kind, PlayContextKind.album);
      expect(context.label, 'After Hours · Audius');
    });

    testWidgets('a play started meanwhile wins: nothing is played or '
        'written', (tester) async {
      final rig = MenuRig();
      await rig.pump(tester, _tile(_album));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(OnlineCardTile)),
      );
      await _openMenu(tester, _album);
      await tester.tap(find.text(_en.libraryPlay));
      await tester.pump();
      await tester.runAsync(settle);
      // The user starts another play while the plugin is still answering.
      container.read(playRequestsProvider.notifier).begin();
      rig.client.details.single.answer(detailOk(tracks: ['a']));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(rig.commands.calls, isEmpty);
      expect(rig.writer.written, isEmpty);
      expect(find.text(_en.libraryPlayFailed), findsNothing);
    });

    testWidgets('a failed fetch says playback failed', (tester) async {
      final rig = MenuRig();
      await rig.pump(tester, _tile(_artist));
      await _openMenu(tester, _artist);
      await tester.tap(find.text(_en.libraryShuffle));
      await tester.pump();
      await tester.runAsync(settle);
      expect(rig.client.details.single.role, 'artist');
      rig.client.details.single.answer(
        const OnlineFailed(OnlineFailure(OnlineFailureKind.server)),
      );
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(find.text(_en.libraryPlayFailed), findsOneWidget);
      expect(rig.commands.calls, isEmpty);
    });

    testWidgets('the run is cancelled when its page is closed and nothing '
        'is played', (tester) async {
      final rig = MenuRig();
      final router = await rig.pump(
        tester,
        const Text('home'),
        routes: [
          GoRoute(
            path: '/page',
            builder: (_, _) => Scaffold(body: _tile(_album)),
          ),
        ],
      );
      unawaited(router.push('/page'));
      await tester.pumpAndSettle();
      await _openMenu(tester, _album);
      await tester.tap(find.text(_en.libraryPlay));
      await tester.pump();
      await tester.runAsync(settle);
      final call = rig.client.details.single;
      expect(call.cancel.isCancelled, isFalse);
      router.pop();
      await tester.pumpAndSettle();
      expect(call.cancel.isCancelled, isTrue);
      await tester.runAsync(settle);
      expect(rig.commands.calls, isEmpty);
      expect(rig.writer.written, isEmpty);
    });
  });

  group('the album footer', () {
    testWidgets('loads the album, writes its rows and queues them next', (
      tester,
    ) async {
      final rig = MenuRig();
      await rig.pump(tester, _tile(_album));
      await _openMenu(tester, _album);
      await tester.tap(find.text(_en.libraryMenuPlayNext));
      await tester.pump();
      await tester.runAsync(settle);
      expect(rig.writer.written, isEmpty);
      rig.client.details.single.answer(detailOk(tracks: ['a', 'b', 'c']));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(rig.writer.written.single, ['a', 'b', 'c']);
      expect(
        rig.commands.calls.whereType<PlayNextCall>().single.tracks,
        hasLength(3),
      );
      expect(find.text(_en.libraryMenuPlayingNext), findsOneWidget);
    });

    testWidgets('add to queue appends; an empty album says it could not', (
      tester,
    ) async {
      final rig = MenuRig();
      await rig.pump(tester, _tile(_album));
      await _openMenu(tester, _album);
      await tester.tap(find.text(_en.libraryMenuAddToQueue));
      await tester.pump();
      await tester.runAsync(settle);
      rig.client.details.single.answer(detailOk());
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(find.text(_en.libraryMenuQueueFailed), findsOneWidget);
      expect(rig.writer.written, isEmpty);
      expect(rig.commands.calls, isEmpty);
    });

    testWidgets('does not stop a play that started meanwhile', (tester) async {
      final rig = MenuRig();
      await rig.pump(tester, _tile(_album));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(OnlineCardTile)),
      );
      await _openMenu(tester, _album);
      await tester.tap(find.text(_en.libraryMenuAddToQueue));
      await tester.pump();
      await tester.runAsync(settle);
      container.read(playRequestsProvider.notifier).begin();
      rig.client.details.single.answer(detailOk(tracks: ['a']));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(rig.commands.calls.whereType<EnqueueCall>(), hasLength(1));
    });
  });

  testWidgets('a row of an album in a list has the same menu and no heart or '
      'more button', (tester) async {
    final rig = MenuRig();
    await rig.pump(
      tester,
      OnlineCardRow(card: _album, listKey: BrowseListKey(browseKey, 0)),
    );
    expect(find.byType(LibraryMoreButton), findsNothing);
    expect(find.byType(OnlineFavoriteButton), findsNothing);
    await _openMenu(tester, _album);
    expect(find.text(_en.libraryShuffle), findsOneWidget);
  });
}
