import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/browse/album_artist_queries.dart'
    show albumSummaries, artistSummaries;
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/data/home/home_reads.dart' show readAddedIds;
import 'package:hilody/src/library/data/membership/saved_item_store.dart';
import 'package:hilody/src/library/data/membership/saved_item_writes.dart'
    show saveItemWrite;
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart'
    show SavedItemSnapshot;
import 'package:hilody/src/library/state/play/play_requests.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/library/ui/menus/more_button.dart';
import 'package:hilody/src/online/state/actions/online_copy_link.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/rows/online_favorite_button.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart'
    show pluginSourceAccount;
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KMenuActionBar, KSpinner, buildHilodyTheme;
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

import '../../../support/icon_button_finders.dart';
import '../../../database/support/test_db.dart';
import '../../../library/browse/support/library_fixture.dart';
import '../../../library/ui/membership/membership_invariant.dart';
import '../../../plugins/data/store_test_support.dart' show testInstallId;
import '../../match/match_fakes.dart' show playingRow;
import '../../match/song_matcher.dart';
import '../../state/browse/browse_fixtures.dart' show browseKey;
import '../../state/browse/browse_test_support.dart' show settle, testScripts;
import '../../state/detail/detail_support.dart' show FakeDetailBrowse, detailOk;
import '../../tracks/tracks_test_support.dart'
    show configOf, installStreaming, storageOf;
import '../online_ui_support.dart' show audius, sourceId;
import '../../../library/ui/menus/menu_pump.dart' show tapMenuRow;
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

Finder get _next => byMenuAction(_en.libraryMenuPlayNext);
Finder get _queueEnd => byMenuAction(_en.libraryMenuAddToQueueEnd);
Finder get _playlistSlot => byMenuAction(_en.libraryMenuAddToPlaylist);

Future<void> _openMenu(WidgetTester tester, OnlineCard card) async {
  await tester.longPress(find.text(card.title));
  await settleMenu(tester);
}

void main() {
  testWidgets('a view-only album over 200 songs adds 200 and says so', (
    tester,
  ) async {
    final rig = MenuRig(
      capabilities: const OnlineCapabilities(plays: false, album: true),
    );
    final matcher = SongMatcher();
    await rig.pump(
      tester,
      _tile(_album),
      extra: [
        playMatcherProvider.overrideWithValue(matcher),
        playingSourcesProvider.overrideWithValue(AsyncData([playingRow('yt')])),
        remoteSourcesProvider.overrideWithValue(RemoteSources.unknown),
      ],
    );
    await _openMenu(tester, _album);
    await tester.tap(find.text(_en.libraryMenuAddToLibrary));
    await tester.pumpAndSettle();
    await tester.runAsync(settle);
    rig.client.details.single.answer(
      detailOk(tracks: [for (var i = 0; i < 201; i++) 't$i']),
    );
    await tester.runAsync(settle);
    await tester.pumpAndSettle();

    expect(rig.membership.added.single, hasLength(200));
    expect(
      find.text(
        '${_en.libraryAddedManyToLibrary(200)}. ${_en.onlineMatchCapped(200)}',
      ),
      findsOneWidget,
    );
  });

  for (final had in [0, 1]) {
    testWidgets('a view-only album adds its versions to the library ($had '
        'there already), saves no album and still says Add to library', (
      tester,
    ) async {
      final rig = MenuRig(
        capabilities: const OnlineCapabilities(plays: false, album: true),
      );
      rig.membership.already = had;
      final matcher = SongMatcher();
      await rig.pump(
        tester,
        _tile(_album),
        extra: [
          playMatcherProvider.overrideWithValue(matcher),
          playingSourcesProvider.overrideWithValue(
            AsyncData([playingRow('yt')]),
          ),
          remoteSourcesProvider.overrideWithValue(RemoteSources.unknown),
        ],
      );
      await _openMenu(tester, _album);
      await tester.tap(find.text(_en.libraryMenuAddToLibrary));
      await tester.pumpAndSettle();
      await tester.runAsync(settle);
      rig.client.details.single.answer(detailOk(tracks: ['t1', 't2']));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();

      expect(rig.membership.added.single, [
        SongMatcher.trackOf('t1'),
        SongMatcher.trackOf('t2'),
      ]);
      expect(rig.writer.savedItems, isEmpty);
      expect(rig.writer.written, isEmpty);
      expect(
        find.text(
          had == 0
              ? _en.libraryAddedManyToLibrary(2)
              : _en.libraryAddedSomeToLibrary(1, 1),
        ),
        findsOneWidget,
      );
      await _openMenu(tester, _album);
      expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
      expect(find.text(_en.libraryMenuRemoveFromLibrary), findsNothing);
    });
  }

  testWidgets('an album card opens a menu: source in its header, play, '
      'shuffle, copy, advanced and the bar', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _tile(_album));
    await _openMenu(tester, _album);
    expect(find.text('Audius'), findsOneWidget);
    expect(find.text(_en.libraryPlay), findsOneWidget);
    expect(find.text(_en.libraryShuffle), findsOneWidget);
    expect(find.text(_en.libraryMenuCopy), findsNothing);
    expect(_next, findsOneWidget);
    expect(_queueEnd, findsOneWidget);
    expect(_playlistSlot, findsOneWidget);
    expect(find.textContaining('Ask AI'), findsNothing);
    await tapMenuRow(tester, find.text(_en.libraryMenuAdvanced));
    await settleMenu(tester);
    expect(find.text(_en.libraryMenuCopy), findsOneWidget);
  });

  testWidgets('an album card offers to save it as a playlist; an artist card '
      'does not', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _tile(_album));
    await _openMenu(tester, _album);
    expect(find.text(_en.onlineSaveAsPlaylist), findsOneWidget);
    expect(find.text(_en.onlineSaveHint), findsOneWidget);
    expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(_en.libraryMenuAddToLibrary)).dy,
      lessThan(tester.getTopLeft(find.text(_en.onlineSaveAsPlaylist)).dy),
    );
    expect(rig.client.details, isEmpty, reason: 'nothing runs until chosen');
    expect(rig.writer.written, isEmpty);

    final other = MenuRig();
    await other.pump(tester, _tile(_artist));
    await _openMenu(tester, _artist);
    expect(find.text(_en.onlineSaveAsPlaylist), findsNothing);
    expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);
    expect(find.text(_en.libraryMenuRemoveFromLibrary), findsNothing);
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

  testWidgets('an artist card has no bar', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _tile(_artist));
    await _openMenu(tester, _artist);
    expect(find.text(_en.libraryPlay), findsOneWidget);
    expect(find.byType(KMenuActionBar), findsNothing);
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

  testWidgets('a plugin with no album page keeps only the link in the menu', (
    tester,
  ) async {
    final rig = MenuRig(capabilities: const OnlineCapabilities());
    await rig.pump(tester, _tile(_album));
    await tester.longPress(find.text(_album.title));
    await settleMenu(tester);
    expect(find.text(_en.libraryShuffle), findsNothing);
    expect(find.text(_en.libraryMenuCopy), findsOneWidget);
  });

  testWidgets('no link that passes the rule, no link to copy or open', (
    tester,
  ) async {
    final rig = MenuRig(copyable: false);
    await rig.pump(tester, _tile(_album));
    await _openMenu(tester, _album);
    await tapMenuRow(tester, find.text(_en.libraryMenuAdvanced));
    await settleMenu(tester);
    expect(find.text(_en.libraryInfoOpenOn('Audius')), findsNothing);
    await tapMenuRow(tester, find.text(_en.libraryMenuCopy));
    await settleMenu(tester);
    expect(find.text(_album.webUrl!), findsNothing);
    expect(find.text('The Weeknd – After Hours'), findsOneWidget);
  });

  testWidgets('open on the source hands the link to the system', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(tester, _tile(_album));
    await _openMenu(tester, _album);
    await tapMenuRow(tester, find.text(_en.libraryMenuAdvanced));
    await settleMenu(tester);
    await tapMenuRow(tester, find.text(_en.libraryInfoOpenOn('Audius')));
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
    await tapMenuRow(tester, find.text(_en.libraryMenuAdvanced));
    await settleMenu(tester);
    await tapMenuRow(tester, find.text(_en.libraryMenuCopy));
    await settleMenu(tester);
    expect(find.text(_en.libraryMenuCopyFieldAlbumName), findsOneWidget);
    await tapMenuRow(tester, find.text(_album.webUrl!));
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

  group('the album bar', () {
    testWidgets('loads the album, writes its rows and queues them next', (
      tester,
    ) async {
      final rig = MenuRig();
      await rig.pump(tester, _tile(_album));
      await _openMenu(tester, _album);
      await tester.tap(_next);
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
      await tester.tap(_queueEnd);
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
      await tester.tap(_queueEnd);
      await tester.pump();
      await tester.runAsync(settle);
      container.read(playRequestsProvider.notifier).begin();
      rig.client.details.single.answer(detailOk(tracks: ['a']));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(rig.commands.calls.whereType<EnqueueCall>(), hasLength(1));
    });
  });

  group('the slots of the bar', () {
    testWidgets('the like-all heart is dimmed and says why', (tester) async {
      final rig = MenuRig();
      await rig.pump(tester, _tile(_album));
      await _openMenu(tester, _album);
      expect(
        bySheetIconButton(
          '${_en.libraryMenuFavoriteAll}, ${_en.onlineMenuBarNoFavoriteAll}',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the playlist slot spins while it loads, loads once, and the '
        'menu stays usable', (tester) async {
      final semantics = tester.ensureSemantics();
      final rig = MenuRig();
      await rig.pump(tester, _tile(_album));
      await _openMenu(tester, _album);
      final size = tester.getSize(_playlistSlot);
      await tester.tap(_playlistSlot);
      await tester.pump();
      await tester.runAsync(settle);
      final busy = byMenuAction(
        '${_en.libraryMenuAddToPlaylist}, ${_en.onlineMenuBarLoading}',
      );
      expect(busy, findsOneWidget);
      expect(find.byType(KSpinner), findsOneWidget);
      expect(tester.getSize(busy), size);
      await tester.tap(busy);
      await tester.pump();
      await tester.runAsync(settle);
      expect(rig.client.details, hasLength(1));
      // The other slots still work.
      await tester.tap(_queueEnd);
      await tester.pump(const Duration(seconds: 1));
      expect(rig.client.details, hasLength(2));
      semantics.dispose();
    });

    testWidgets('the playlist slot writes the rows for its picker', (
      tester,
    ) async {
      final rig = MenuRig();
      await rig.pump(tester, _tile(_album));
      await _openMenu(tester, _album);
      await tester.tap(_playlistSlot);
      await tester.pump();
      await tester.runAsync(settle);
      rig.client.details.single.answer(detailOk(tracks: ['a', 'b']));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(rig.writer.written.single, ['a', 'b']);
    });

    testWidgets('the playlist slot loads the songs once and opens no picker '
        'when the menu closed meanwhile', (tester) async {
      final rig = MenuRig();
      await rig.pump(tester, _tile(_album));
      await _openMenu(tester, _album);
      await tester.tap(_playlistSlot);
      await tester.pump();
      await tester.runAsync(settle);
      await tester.tapAt(const Offset(2, 2));
      await tester.pump(const Duration(seconds: 1));
      rig.client.details.single.answer(detailOk(tracks: ['a', 'b']));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(rig.client.details, hasLength(1));
      expect(rig.writer.written, isEmpty);
    });

    testWidgets('songs that could not be written close the menu, so the '
        'message is seen', (tester) async {
      final rig = MenuRig();
      rig.writer.failure = StateError('refused');
      await rig.pump(tester, _tile(_album));
      await _openMenu(tester, _album);
      await tester.tap(_playlistSlot);
      await tester.pump();
      await tester.runAsync(settle);
      rig.client.details.single.answer(detailOk(tracks: ['a', 'b']));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(find.byType(KMenuActionBar), findsNothing);
      expect(find.text(_en.playlistAddFailed).hitTestable(), findsOneWidget);
    });

    testWidgets('a failed load says it over the open menu', (tester) async {
      final rig = MenuRig();
      await rig.pump(tester, _tile(_album));
      await _openMenu(tester, _album);
      await tester.tap(_playlistSlot);
      await tester.pump();
      await tester.runAsync(settle);
      rig.client.details.single.answer(
        const OnlineFailed(OnlineFailure(OnlineFailureKind.server)),
      );
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(find.byType(KMenuActionBar), findsOneWidget);
      expect(find.text(_en.playlistAddFailed).hitTestable(), findsOneWidget);
      expect(find.text(_en.libraryMenuQueueFailed), findsNothing);
    });

    testWidgets('go to offers the album itself and its artist', (tester) async {
      const card = OnlineCard(
        kind: OnlineCardKind.album,
        id: 'after-hours',
        title: 'After Hours',
        artists: [CardRef(id: 'the-weeknd', name: 'The Weeknd')],
      );
      final rig = MenuRig();
      await rig.pump(tester, _tile(card));
      await _openMenu(tester, card);
      await tapMenuRow(tester, find.text(_en.libraryMenuGoTo));
      await settleMenu(tester);
      expect(find.text(_en.libraryMenuKindArtist), findsOneWidget);
      await tapMenuRow(tester, find.text(_en.libraryMenuKindAlbum));
      await settleMenu(tester);
      expect(find.text('album page after-hours'), findsOneWidget);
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

  group('Thêm / Bỏ khỏi thư viện (saved albums)', () {
    testWidgets('saved album shows Remove from library; tapping un-saves', (
      tester,
    ) async {
      final rig = MenuRig();
      rig.savedItems.saved.add((SavedItemKind.album, _album.id));
      await rig.pump(tester, _tile(_album));
      await _openMenu(tester, _album);
      expect(find.text(_en.libraryMenuRemoveFromLibrary), findsOneWidget);
      expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);
      expect(rig.client.details, isEmpty);

      await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
      await tester.pumpAndSettle();
      expect(rig.savedItems.unsaved, hasLength(1));
      expect(rig.savedItems.unsaved.single.remoteId, _album.id);
      expect(rig.savedItems.unsaved.single.kind, SavedItemKind.album);
      expect(find.text(_en.libraryRemovedOne(_album.title)), findsOneWidget);
    });

    testWidgets('read failure falls back to Add to library', (tester) async {
      final rig = MenuRig();
      rig.savedItems.readFailure = StateError('db busy');
      await rig.pump(tester, _tile(_album));
      await _openMenu(tester, _album);
      expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
      expect(find.text(_en.libraryMenuRemoveFromLibrary), findsNothing);
    });

    testWidgets(
      'album whose every row is tombstoned shows Add to library (real SavedItemStore)',
      (tester) async {
        final db = openTestDb();
        addTearDown(db.close);
        final pluginRow = audius();
        final srcUid = sourceUidForRemote(
          SourceKind.plugin,
          pluginSourceAccount(pluginRow),
          sourceId,
        );
        final srcId = await addSource(
          db,
          kind: SourceKind.plugin,
          name: 'Audius',
          root: sourceId,
        );
        final t1 = TrackId(
          await addLibraryTrack(
            db,
            source: srcId,
            locator: 's1',
            title: 'Blinding Lights',
            status: TrackStatus.remote,
          ),
        );
        await saveItemWrite(
          db,
          sourceId: srcId,
          sourceUid: srcUid,
          kind: SavedItemKind.album,
          remoteId: _album.id,
          snapshot: const SavedItemSnapshot(
            title: 'After Hours',
            artistLine: 'The Weeknd',
            trackCount: 1,
            capped: false,
          ),
          ids: [t1],
          complete: true,
          capped: false,
          now: 1000,
          createIfMissing: true,
        );
        // Tombstone every saved_item_tracks row -> item reads as not saved.
        await db.customStatement(
          'UPDATE saved_item_tracks SET deleted_at = 2000',
        );
        await db.customStatement(
          'UPDATE tracks SET in_library = 0 WHERE id = ?',
          [t1.value],
        );

        final rig = MenuRig(customSavedItems: SavedItemStore(db));
        await rig.pump(tester, _tile(_album));
        await _openMenu(tester, _album);
        expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
        expect(find.text(_en.libraryMenuRemoveFromLibrary), findsNothing);
      },
    );

    testWidgets(
      'tapping Add to library fetches once and saves; second tap while in flight does nothing',
      (tester) async {
        final rig = MenuRig();
        await rig.pump(tester, _tile(_album));
        await _openMenu(tester, _album);
        await tester.tap(find.text(_en.libraryMenuAddToLibrary));
        await tester.pumpAndSettle();
        await tester.runAsync(settle);
        expect(rig.client.details, hasLength(1));

        // Open menu again and tap Add while first fetch is still pending.
        await _openMenu(tester, _album);
        await tester.tap(find.text(_en.libraryMenuAddToLibrary));
        await tester.pumpAndSettle();
        await tester.runAsync(settle);
        expect(
          rig.client.details,
          hasLength(1),
          reason: 'in-flight guard blocks second fetch',
        );

        rig.client.details.single.answer(detailOk(tracks: ['a', 'b']));
        await tester.runAsync(settle);
        await tester.pumpAndSettle();

        expect(rig.writer.savedItems, hasLength(1));
        final call = rig.writer.savedItems.single;
        expect(call.kind, SavedItemKind.album);
        expect(call.remoteId, _album.id);
        expect(call.ids, ['a', 'b']);
        expect(call.complete, isTrue);
        expect(call.capped, isFalse);
        expect(find.text(_en.libraryAddedManyToLibrary(2)), findsOneWidget);
      },
    );

    testWidgets(
      'real DB integration: saving an album card puts songs into Bài hát, Album, Nghệ sĩ, and Mới thêm',
      (tester) async {
        late AppDatabase db;
        late PluginRows rows;
        late String installId;
        late OnlineTrackWriter writer;
        await tester.runAsync(() async {
          db = openTestDb();
          rows = PluginRows(db, clock: () => 1000);
          installId = testInstallId();
          await installStreaming(rows, installId: installId);
          writer = OnlineTrackWriter(
            db,
            rows,
            configOf(db, rows),
            storageOf(db),
            now: () => 5000,
          );
        });
        addTearDown(db.close);

        tester.view.physicalSize = const Size(412, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final client = FakeDetailBrowse();
        final container = ProviderContainer(
          retry: (_, _) => null,
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            pluginRowsProvider.overrideWithValue(rows),
            onlineTrackWriterProvider.overrideWithValue(writer),
            onlineBrowseClientProvider.overrideWithValue(client),
            onlineSourceScriptsProvider(installId)
                .overrideWith((ref) => ref.watch(testScripts)),
            onlineCapabilitiesProvider(installId).overrideWithValue(
              const OnlineCapabilities(album: true, artist: true),
            ),
            copyableLinkProvider.overrideWith((ref, key) async => true),
            playbackCommandsProvider.overrideWithValue(FakePlaybackCommands()),
            nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 180,
                    height: 260,
                    child: OnlineCardTile(
                      card: _album,
                      listKey: SearchListKey((
                        installId: installId,
                        query: 'q',
                      )),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          await tester.runAsync(
            () => songIds(
              db,
              const AllSongs(),
              SortOrder.by(SortCriterion.title),
              '',
            ),
          ),
          isEmpty,
        );
        expect(await tester.runAsync(() => albumSummaries(db)), isEmpty);
        expect(await tester.runAsync(() => artistSummaries(db)), isEmpty);
        expect(
          await tester.runAsync(() => readAddedIds(db, limit: 20)),
          isEmpty,
        );

        await _openMenu(tester, _album);
        await tester.tap(find.text(_en.libraryMenuAddToLibrary));
        await tester.pumpAndSettle();
        await tester.runAsync(settle);

        client.details.single.answer(
          const OnlineOk(
            DetailRead(
              OnlineDetail(
                header: DetailHeader(
                  title: 'After Hours',
                  artists: [CardRef(id: 'ar-1', name: 'The Weeknd')],
                  year: 2020,
                  trackCount: 2,
                ),
                tracks: [
                  OnlineCard(
                    kind: OnlineCardKind.track,
                    id: 'tr-1',
                    title: 'Blinding Lights',
                    artist: 'The Weeknd',
                    artists: [CardRef(id: 'ar-1', name: 'The Weeknd')],
                    album: CardRef(id: 'after-hours', name: 'After Hours'),
                    duration: Duration(minutes: 3, seconds: 20),
                  ),
                  OnlineCard(
                    kind: OnlineCardKind.track,
                    id: 'tr-2',
                    title: 'Save Your Tears',
                    artist: 'The Weeknd',
                    artists: [CardRef(id: 'ar-1', name: 'The Weeknd')],
                    album: CardRef(id: 'after-hours', name: 'After Hours'),
                    duration: Duration(minutes: 3, seconds: 35),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.runAsync(settle);
        await tester.pumpAndSettle();

        expect(find.text(_en.libraryAddedManyToLibrary(2)), findsOneWidget);

        // Verify Bài hát, Album, Nghệ sĩ, Mới thêm on the real database.
        final songs = (await tester.runAsync(
          () => songIds(
            db,
            const AllSongs(),
            SortOrder.by(SortCriterion.title),
            '',
          ),
        ))!;
        expect(songs, hasLength(2));
        final albums = (await tester.runAsync(() => albumSummaries(db)))!;
        expect(albums.map((a) => a.title), ['After Hours']);
        final artists = (await tester.runAsync(() => artistSummaries(db)))!;
        expect(artists.map((a) => a.name), ['The Weeknd']);
        final added = (await tester.runAsync(
          () => readAddedIds(db, limit: 20),
        ))!;
        expect(added, unorderedEquals(songs));

        await tester.runAsync(() async {
          await expectLibraryMembershipInvariant(db);
          await expectSavedItemInvariant(db);
        });

        // Re-opening the card menu now shows Remove from library.
        await _openMenu(tester, _album);
        expect(find.text(_en.libraryMenuRemoveFromLibrary), findsOneWidget);
      },
    );
  });
}
