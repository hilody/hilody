import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru/src/online/data/tracks/online_track_writer.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/domain/contract/declared_scripts.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/actions/online_radio.dart';
import 'package:kanaru/src/plugins/data/run/run_cancel.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/ui/menus/online_menu_actions.dart';
import 'package:kanaru/src/online/ui/menus/online_menu_present.dart';
import 'package:kanaru/src/online/ui/rows/online_card_row.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/add_to_playlist/support/flow_harness.dart';
import '../../../library/ui/add_to_playlist/support/picker_host.dart';
import '../../state/browse/browse_fixtures.dart' show browseKey;
import '../../state/detail/detail_support.dart' show artistKey;
import '../online_ui_support.dart' show sourceId;
import 'menu_support.dart';

const _cardId = 'blinding-lights';

OnlineCard _song({
  Duration? duration = const Duration(minutes: 3, seconds: 20),
  List<CardRef> artists = const [CardRef(id: 'the-weeknd', name: 'The Weeknd')],
  String? webUrl = 'https://music.audius.co/the-weeknd/blinding-lights',
  String? artist = 'The Weeknd',
  String? subtitle,
}) => OnlineCard(
  kind: OnlineCardKind.track,
  id: _cardId,
  title: 'Blinding Lights',
  artist: artist,
  subtitle: subtitle,
  artists: artists,
  duration: duration,
  webUrl: webUrl,
);

final _list = BrowseListKey(browseKey, 0);

Widget _row(OnlineCard card, [OnlineListKey? key]) =>
    OnlineCardRow(card: card, listKey: key ?? _list, onPlay: () {});

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

/// Opens the menu of the row with its ⋮.
Future<void> _openMore(WidgetTester tester) async {
  await tester.tap(find.byIcon(KIcons.moreVert));
  await settleMenu(tester);
}

/// Records radio starts; answers with [result].
class _FakeRadio implements OnlineRadio {
  final starts = <String>[];
  RunCancel? cancel;
  OnlinePlayResult result = OnlinePlayResult.played;

  @override
  Future<OnlinePlayResult> start(
    String installId,
    DeclaredScripts scripts,
    OnlineCard seed,
    String sourceName, {
    required RunCancel cancel,
  }) async {
    starts.add('${seed.id}@$sourceName');
    this.cancel = cancel;
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _withRelated = OnlineCapabilities(artist: true, related: true);

void main() {
  testWidgets('with a related script the menu offers a radio from the song', (
    tester,
  ) async {
    final radio = _FakeRadio();
    final rig = MenuRig(capabilities: _withRelated);
    await rig.pump(
      tester,
      _row(_song()),
      extra: [onlineRadioProvider.overrideWithValue(radio)],
    );
    await _openMore(tester);
    expect(find.text(_en.onlineStartRadio), findsOneWidget);
    expect(find.text(_en.onlineStartRadioHint('Audius')), findsOneWidget);
    await tester.tap(find.text(_en.onlineStartRadio));
    await settleMenu(tester);
    expect(radio.starts, ['$_cardId@Audius']);
  });

  testWidgets('a failed radio says playback could not start', (tester) async {
    final radio = _FakeRadio()..result = OnlinePlayResult.failed;
    final rig = MenuRig(capabilities: _withRelated);
    await rig.pump(
      tester,
      _row(_song()),
      extra: [onlineRadioProvider.overrideWithValue(radio)],
    );
    await _openMore(tester);
    await tester.tap(find.text(_en.onlineStartRadio));
    await settleMenu(tester);
    expect(find.text(_en.libraryPlayFailed), findsOneWidget);
  });

  testWidgets('a live station (no duration) has no radio row', (tester) async {
    final rig = MenuRig(capabilities: _withRelated);
    await rig.pump(tester, _row(_song(duration: null)));
    await _openMore(tester);
    expect(find.text(_en.onlineStartRadio), findsNothing);
  });

  testWidgets('the menu has the rows of an online song and no others', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);

    expect(find.text('Blinding Lights'), findsWidgets);
    expect(find.text('Audius · 3:20'), findsOneWidget);
    expect(find.text(_en.libraryFavoriteAdd), findsOneWidget);
    expect(find.text(_en.libraryMenuAddToPlaylist), findsOneWidget);
    expect(find.text('Go to artist: The Weeknd'), findsOneWidget);
    expect(find.text(_en.onlineMenuCopyLink), findsOneWidget);
    expect(find.text(_en.libraryInfoOpenOn('Audius')), findsOneWidget);
    expect(find.text(_en.libraryMenuPlayNext), findsOneWidget);
    expect(find.text(_en.libraryMenuAddToQueue), findsOneWidget);
    // Not drawn for online songs.
    expect(find.textContaining('Ask AI'), findsNothing);
    expect(find.textContaining('Download'), findsNothing);
    expect(find.textContaining('radio'), findsNothing);
  });

  testWidgets('a song with no duration names only the source', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song(duration: null)));
    await _openMore(tester);
    expect(find.text('Audius'), findsOneWidget);
  });

  testWidgets('a song that is a favourite offers to remove it', (tester) async {
    final rig = MenuRig()..setFavorites({_cardId});
    await rig.pump(tester, _row(_song()));
    await tester.pump();
    await _openMore(tester);
    expect(find.text(_en.libraryFavoriteRemove), findsOneWidget);
  });

  testWidgets('the header of a song without artist says so, not the subtitle', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(
      tester,
      _row(_song(artist: null, artists: const [], subtitle: 'plugin subtitle')),
    );
    await _openMore(tester);
    // Row line 2 and the menu header; the subtitle is only the row's line 3.
    expect(find.text(_en.libraryInfoUnknownArtist), findsNWidgets(2));
    expect(find.text('plugin subtitle'), findsOneWidget);
  });

  testWidgets('no artist page, no artist id, or no link leave their rows out', (
    tester,
  ) async {
    final rig = MenuRig(
      capabilities: const OnlineCapabilities(),
      copyable: false,
    );
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    expect(find.textContaining('Go to artist'), findsNothing);
    expect(find.text(_en.onlineMenuCopyLink), findsNothing);
    expect(find.text(_en.libraryInfoOpenOn('Audius')), findsNothing);
    expect(find.text(_en.libraryMenuAddToPlaylist), findsOneWidget);
  });

  testWidgets('an artist with no id has no "go to artist" row', (tester) async {
    final rig = MenuRig();
    await rig.pump(
      tester,
      _row(_song(artists: const [CardRef(name: 'The Weeknd')])),
    );
    await _openMore(tester);
    expect(find.textContaining('Go to artist'), findsNothing);
  });

  testWidgets('on that artist\'s own page the row is left out', (tester) async {
    final rig = MenuRig();
    await rig.pump(
      tester,
      _row(
        _song(
          artists: const [CardRef(id: 'art-1', name: 'The Weeknd')],
        ),
        DetailListKey(artistKey),
      ),
    );
    await _openMore(tester);
    expect(find.textContaining('Go to artist'), findsNothing);
  });

  testWidgets('"go to artist" opens the artist page', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    await tester.tap(find.text('Go to artist: The Weeknd'));
    await tester.pumpAndSettle();
    expect(find.text('artist page the-weeknd'), findsOneWidget);
  });

  testWidgets('opening and closing the menu writes nothing', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    // Close it by tapping outside the panel.
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(find.text(_en.libraryMenuPlayNext), findsNothing);
    expect(rig.writer.written, isEmpty);
    expect(rig.favoriteAction.calls, isEmpty);
    expect(rig.commands.calls, isEmpty);
  });

  testWidgets('long press and right click open the same menu', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await tester.longPress(find.text('Blinding Lights'));
    await settleMenu(tester);
    expect(find.text(_en.libraryMenuPlayNext), findsOneWidget);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();

    final mouse = await tester.startGesture(
      tester.getCenter(find.text('Blinding Lights')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await mouse.up();
    await settleMenu(tester);
    expect(find.text(_en.libraryMenuPlayNext), findsOneWidget);
  });

  testWidgets('the heart row writes once and says so; remove says so too', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    await tester.tap(find.text(_en.libraryFavoriteAdd));
    await settleMenu(tester);
    expect(rig.favoriteAction.calls, [(id: _cardId, favorite: true)]);
    expect(find.text(_en.onlineFavoriteAdded), findsOneWidget);
    expect(find.text(_en.libraryMenuPlayNext), findsNothing);

    await tester.pump(const Duration(seconds: 6));
    rig.setFavorites({_cardId});
    await tester.pump();
    await _openMore(tester);
    await tester.tap(find.text(_en.libraryFavoriteRemove));
    await settleMenu(tester);
    expect(rig.favoriteAction.calls.last, (id: _cardId, favorite: false));
    expect(find.text(_en.onlineFavoriteRemoved), findsOneWidget);
  });

  testWidgets('a failed favourite write says so', (tester) async {
    final rig = MenuRig();
    rig.favoriteAction.failure = const OnlineWriteRefused('plugin gone');
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    await tester.tap(find.text(_en.libraryFavoriteAdd));
    await settleMenu(tester);
    expect(find.text(_en.libraryFavoriteFailed), findsOneWidget);
    expect(find.text(_en.onlineFavoriteAdded), findsNothing);
  });

  testWidgets('the footer writes the one row when pressed, then queues it', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    expect(rig.writer.written, isEmpty);
    await tester.tap(find.text(_en.libraryMenuPlayNext));
    await settleMenu(tester);
    expect(rig.writer.written, [
      [_cardId],
    ]);
    expect(rig.commands.calls, hasLength(1));
    expect(find.text(_en.libraryMenuPlayingNext), findsOneWidget);

    await tester.pump(const Duration(seconds: 6));
    await _openMore(tester);
    await tester.tap(find.text(_en.libraryMenuAddToQueue));
    await settleMenu(tester);
    expect(rig.writer.written, hasLength(2));
    expect(find.text(_en.libraryMenuQueued), findsOneWidget);
  });

  testWidgets('copy link puts the link on the clipboard and says so', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    await tester.tap(find.text(_en.onlineMenuCopyLink));
    await settleMenu(tester);
    expect(rig.clipboard, [
      'https://music.audius.co/the-weeknd/blinding-lights',
    ]);
    expect(find.text(_en.onlineMenuLinkCopied), findsOneWidget);
  });

  testWidgets('open on the source hands the link to the system', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    await tester.tap(find.text(_en.libraryInfoOpenOn('Audius')));
    await settleMenu(tester);
    expect(rig.opener.opened, [
      Uri.parse('https://music.audius.co/the-weeknd/blinding-lights'),
    ]);
    expect(find.text(_en.libraryInfoOpenLinkFailed), findsNothing);
  });

  testWidgets('a link the system cannot open says so', (tester) async {
    final rig = MenuRig();
    rig.opener.answer = Completer<bool>()..complete(false);
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    await tester.tap(find.text(_en.libraryInfoOpenOn('Audius')));
    await settleMenu(tester);
    expect(find.text(_en.libraryInfoOpenLinkFailed), findsOneWidget);
  });

  testWidgets('two quick presses open one menu', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    final context = tester.element(find.byType(OnlineCardRow));
    final first = openOnlineSongMenu(
      context,
      card: _song(),
      installId: sourceId,
    );
    final second = openOnlineSongMenu(
      context,
      card: _song(),
      installId: sourceId,
    );
    await settleMenu(tester);
    await second;
    expect(find.text(_en.libraryMenuPlayNext), findsOneWidget);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    await first;
  });

  group('Thêm vào playlist…', () {
    testWidgets('writes the one row, then a cancelled picker changes no '
        'playlist', (tester) async {
      final env = await FlowEnv.open(tester);
      final writer = CountingWriter();
      await pumpOpener(
        tester,
        overrides: [
          ...env.overrides,
          onlineTrackWriterProvider.overrideWithValue(writer),
        ],
        onOpen: (context) => unawaited(
          OnlineMenuActions(
            ProviderScope.containerOf(context),
            sourceId,
          ).addToPlaylist(context, _song()),
        ),
      );
      await tester.tap(find.text('open'));
      await pumpFlowUntil(
        tester,
        () => find.text(_en.playlistPickerTitle).evaluate().isNotEmpty,
        reason: 'the picker',
      );
      expect(writer.written, [
        [_cardId],
      ]);
      await settleBusy(tester);
      await tester.tap(find.text(_en.playlistCancel));
      await tester.pumpAndSettle();
      expect(find.text(_en.playlistPickerTitle), findsNothing);
      final summaries = await env.db(
        tester,
        () => env.store.watchSummaries().first,
      );
      expect(summaries.playlists, isEmpty);
      expect(summaries.favorites.trackCount, 0);
    });
  });
}
