import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/match/play_match_store.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/online/ui/menus/online_card_menu_present.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../../../support/async_settle.dart';
import '../../match/match_fakes.dart';
import '../../state/browse/browse_fixtures.dart' show browseKey;
import '../menus/menu_support.dart';
import '../online_ui_support.dart' show sourceId;

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

const _song = OnlineCard(
  kind: OnlineCardKind.track,
  id: 'hello',
  title: 'Hello',
  artist: 'Adele',
  artists: [CardRef(id: 'adele', name: 'Adele')],
  duration: Duration(minutes: 3, seconds: 20),
  webUrl: 'https://music.example.com/adele/hello',
);

/// The remembered version is what the test says.
class _Store implements PlayMatchStore {
  _Store(this.match);

  final StoredMatch? match;

  @override
  Future<StoredMatch?> matchedOf(PlayKey key) async => match;

  @override
  Stream<Map<String, MatchedTrack>> watchMatched(String fromInstall) =>
      Stream.value(const {});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _onYouTube = (track: TrackId(7), targetInstall: 'yt', targetItemId: 'v1');

void main() {
  late FakeMatcher matcher;
  late MenuRig rig;

  setUp(() {
    matcher = FakeMatcher();
    rig = MenuRig(
      capabilities: const OnlineCapabilities(plays: false, artist: true),
    );
  });

  List<Override> extra(StoredMatch? match) => [
    playMatchStoreProvider.overrideWithValue(_Store(match)),
    playMatcherProvider.overrideWithValue(matcher),
    // A lookup waits for these; the rig has no database to read them from.
    playingSourcesProvider.overrideWithValue(AsyncData([playingRow('yt')])),
    remoteSourcesProvider.overrideWithValue(
      RemoteSources({
        sourceId: const RemoteSourceEntry(
          name: 'Audius',
          live: true,
          account: null,
          locked: false,
        ),
        'yt': const RemoteSourceEntry(
          name: 'YouTube',
          live: true,
          account: null,
          locked: false,
        ),
      }),
    ),
  ];

  Future<void> openMenu(WidgetTester tester, StoredMatch? match) async {
    await rig.pump(
      tester,
      OnlineCardRow(
        card: _song,
        listKey: BrowseListKey(browseKey, 0),
        onPlay: () {},
      ),
      extra: extra(match),
    );
    await tester.tap(find.byIcon(KIcons.moreVert));
    await settleIo(tester, andSettle: true);
  }

  testWidgets('no version yet: its length, Choose, and nothing is looked up', (
    tester,
  ) async {
    await openMenu(tester, null);

    expect(find.text('Audius · 3:20'), findsOneWidget);
    expect(find.text(_en.onlineMatchChooseRow), findsOneWidget);
    expect(find.text(_en.onlineMatchLookHint), findsOneWidget);
    expect(find.text(_en.onlineStartRadio), findsNothing);
    expect(matcher.lookups, isEmpty);
    expect(matcher.asked, isEmpty);
    expect(rig.writer.written, isEmpty);
  });

  testWidgets('with a version: where it plays from, and five rows', (
    tester,
  ) async {
    rig.setInLibrary({});
    await openMenu(tester, _onYouTube);

    expect(
      find.text(_en.onlineMatchHeadFrom('Audius', 'YouTube')),
      findsOneWidget,
    );
    expect(find.text(_en.onlineMatchChangeRow), findsOneWidget);
    expect(find.text(_en.onlineMatchInUse('YouTube')), findsOneWidget);
    expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
    // Nothing moved to "Advanced".
    expect(find.text(_en.libraryMenuAdvanced), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a version that is a file has no library row', (tester) async {
    await openMenu(tester, (
      track: const TrackId(7),
      targetInstall: null,
      targetItemId: null,
    ));

    expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);
    expect(find.text(_en.libraryMenuRemoveFromLibrary), findsNothing);
    expect(
      find.text(_en.onlineMatchHeadFrom('Audius', _en.onlineMatchLibraryCopy)),
      findsOneWidget,
    );
  });

  testWidgets('remove from library takes the version out, looking nothing up', (
    tester,
  ) async {
    // The id the rig's library knows the version by.
    final version = rig.writer.idOf('v1');
    rig.setInLibrary({'v1'});
    await openMenu(tester, (
      track: version,
      targetInstall: 'yt',
      targetItemId: 'v1',
    ));

    await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
    await settleIo(tester, andSettle: true);
    // The confirm button of the dialog says the same as the row did.
    await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
    await settleIo(tester, andSettle: true);

    expect(rig.membership.removed, [
      {version},
    ]);
    expect(matcher.lookups, isEmpty);
    expect(rig.writer.written, isEmpty);
  });

  testWidgets('the playlist slot spins while a version is looked up; a menu '
      'closed meanwhile opens no picker', (tester) async {
    await openMenu(tester, null);

    await tester.tap(byMenuAction(_en.libraryMenuAddToPlaylist));
    await settleIo(tester);
    expect(matcher.lookups, hasLength(1));
    expect(
      byMenuAction(
        '${_en.libraryMenuAddToPlaylist}, ${_en.onlineMenuBarLoading}',
      ),
      findsOneWidget,
    );

    await tester.tapAt(const Offset(2, 2));
    await tester.pump(const Duration(seconds: 1));
    matcher.lookups.single.answer(Unsure([version('yt', 'Hello', ms: 260000)]));
    await settleIo(tester, andSettle: true);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('an album card offers to save and queue its songs', (
    tester,
  ) async {
    const album = OnlineCard(
      kind: OnlineCardKind.album,
      id: 'a1',
      title: '25',
      artist: 'Adele',
    );
    await rig.pump(
      tester,
      Consumer(
        builder: (context, ref, _) => TextButton(
          onPressed: () =>
              openOnlineCardMenu(context, card: album, installId: sourceId),
          child: const Text('go'),
        ),
      ),
      extra: extra(null),
    );
    await tester.tap(find.text('go'));
    await settleIo(tester, andSettle: true);

    expect(find.text(_en.libraryPlay), findsOneWidget);
    expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
    expect(find.text(_en.onlineSaveAsPlaylist), findsOneWidget);
    expect(find.byTooltip(_en.libraryMenuAddToPlaylist), findsOneWidget);
    expect(find.byTooltip(_en.libraryMenuPlayNext), findsOneWidget);
  });
}
