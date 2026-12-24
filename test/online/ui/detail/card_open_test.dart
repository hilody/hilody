import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/online/ui/detail/detail_hint.dart';
import 'package:hilody/src/online/ui/rows/online_card_open.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/rows/online_section.dart';
import 'package:hilody/src/online/ui/rows/online_top_result_card.dart';
import 'package:hilody/src/online/ui/search/one_kind_slivers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../online_ui_support.dart' show sourceId;
import '../results_test_support.dart'
    show albumCard, artistCard, playlistCard, searchKey;

const _caps = OnlineCapabilities(album: true, artist: true, playlist: true);
const _listKey = SearchListKey(searchKey);

Future<GoRouter> _pump(
  WidgetTester tester,
  Widget Function(BuildContext) child, {
  OnlineCapabilities? caps = _caps,
  List<Object?>? extras,
}) async {
  final container = ProviderContainer(
    overrides: [
      onlineCapabilitiesProvider(sourceId).overrideWithValue(caps),
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
    ],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) =>
            Scaffold(body: Material(child: child(context))),
      ),
      GoRoute(
        path: '/online/source/:installId/:kind/:id',
        builder: (_, s) {
          extras?.add(s.extra);
          return Text('page ${s.pathParameters['kind']}');
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  return router;
}

/// A grid cell: the tile needs a bounded box.
class _Cell extends StatelessWidget {
  const _Cell(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Align(child: SizedBox(width: 150, height: 240, child: child));
}

void main() {
  group('onlineCardPage', () {
    OnlineCard card(OnlineCardKind kind, [String id = 'x']) =>
        OnlineCard(kind: kind, id: id, title: 't');

    test('album, playlist and artist cards open their page when declared', () {
      expect(
        onlineCardPage(card(OnlineCardKind.album, 'a/b'), sourceId, _caps),
        '/online/source/$sourceId/album/a%2Fb',
      );
      expect(
        onlineCardPage(card(OnlineCardKind.artist), sourceId, _caps),
        '/online/source/$sourceId/artist/x',
      );
      expect(
        onlineCardPage(card(OnlineCardKind.playlist, 'a b/c'), sourceId, _caps),
        '/online/source/$sourceId/playlist/a%20b%2Fc',
      );
    });

    test('nothing for a track, a missing script or a bad id', () {
      expect(onlineCardPage(card(OnlineCardKind.track), sourceId, _caps), null);
      expect(
        onlineCardPage(
          card(OnlineCardKind.playlist),
          sourceId,
          const OnlineCapabilities(album: true, artist: true),
        ),
        null,
      );
      expect(
        onlineCardPage(
          card(OnlineCardKind.album),
          sourceId,
          const OnlineCapabilities(artist: true),
        ),
        null,
      );
      expect(onlineCardPage(card(OnlineCardKind.album), sourceId, null), null);
      expect(
        onlineCardPage(card(OnlineCardKind.album, ''), sourceId, _caps),
        null,
      );
    });
  });

  testWidgets('an album tile opens the album page with its name', (
    tester,
  ) async {
    final extras = <Object?>[];
    await _pump(
      tester,
      (_) => const _Cell(OnlineCardTile(card: albumCard, listKey: _listKey)),
      extras: extras,
    );
    await tester.tap(find.text('After Hours'));
    await tester.pumpAndSettle();
    expect(find.text('page album'), findsOneWidget);
    final hint = extras.single! as DetailHint;
    expect(hint.title, 'After Hours');
    expect(hint.owner, 'The Weeknd');
  });

  testWidgets('an artist tile opens the artist page', (tester) async {
    await _pump(
      tester,
      (_) => const _Cell(OnlineCardTile(card: artistCard, listKey: _listKey)),
    );
    await tester.tap(find.text('Dua Lipa'));
    await tester.pumpAndSettle();
    expect(find.text('page artist'), findsOneWidget);
  });

  testWidgets('a playlist tile opens the playlist page with its name', (
    tester,
  ) async {
    final extras = <Object?>[];
    await _pump(
      tester,
      (_) => const _Cell(OnlineCardTile(card: playlistCard, listKey: _listKey)),
      extras: extras,
    );
    await tester.tap(find.text("Today's Top Hits"));
    await tester.pumpAndSettle();
    expect(find.text('page playlist'), findsOneWidget);
    final hint = extras.single! as DetailHint;
    expect(hint.title, "Today's Top Hits");
    expect(hint.owner, isNull);
  });

  testWidgets('a playlist listing several artists keeps them as its owner', (
    tester,
  ) async {
    final extras = <Object?>[];
    await _pump(
      tester,
      (_) => const _Cell(
        OnlineCardTile(
          card: OnlineCard(
            kind: OnlineCardKind.playlist,
            id: 'pl',
            title: 'Duets',
            artists: [
              CardRef(name: 'Dua Lipa'),
              CardRef(name: 'Elton John'),
            ],
          ),
          listKey: _listKey,
        ),
      ),
      extras: extras,
    );
    await tester.tap(find.text('Duets'));
    await tester.pumpAndSettle();
    expect((extras.single! as DetailHint).owner, 'Dua Lipa, Elton John');
  });

  testWidgets('a tile of a plugin without the script does nothing', (
    tester,
  ) async {
    await _pump(
      tester,
      (_) => const _Cell(OnlineCardTile(card: albumCard, listKey: _listKey)),
      caps: const OnlineCapabilities(),
    );
    await tester.tap(find.text('After Hours'));
    await tester.pumpAndSettle();
    expect(find.textContaining('page '), findsNothing);
  });

  testWidgets('the top result card of an album opens the page; Phát does not', (
    tester,
  ) async {
    await _pump(
      tester,
      (_) => const OnlineTopResultCard(card: albumCard, listKey: _listKey),
    );
    expect(find.text('Phát'), findsOneWidget);
    await tester.tap(find.text('After Hours'));
    await tester.pumpAndSettle();
    expect(find.text('page album'), findsOneWidget);
  });

  testWidgets('a non-track row opens its page, a playlist row too', (
    tester,
  ) async {
    await _pump(
      tester,
      (_) => const OnlineCardRow(
        card: artistCard,
        listKey: SearchListKey(searchKey),
      ),
    );
    await tester.tap(find.text('Dua Lipa'));
    await tester.pumpAndSettle();
    expect(find.text('page artist'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      (_) => const OnlineCardRow(
        card: playlistCard,
        listKey: SearchListKey(searchKey),
      ),
    );
    await tester.tap(find.text("Today's Top Hits"));
    await tester.pumpAndSettle();
    expect(find.text('page playlist'), findsOneWidget);
  });

  testWidgets('section and one-kind rows are keyed by kind and id', (
    tester,
  ) async {
    const cards = [
      OnlineCard(kind: OnlineCardKind.track, id: '1', title: 'Song'),
      OnlineCard(kind: OnlineCardKind.album, id: '1', title: 'Album'),
    ];
    const section = PageSection(layout: SectionLayout.list, cards: cards);
    for (final slivers in <List<Widget> Function(BuildContext)>[
      (context) => onlineSectionSlivers(
        context,
        section,
        listKey: _listKey,
        page: null,
        onPlay: (_) {},
      ),
      (context) => oneKindSlivers(
        context,
        const SearchResults(sections: [section], rowsLoaded: 2, oneKind: true),
        listKey: _listKey,
        onPlay: (_) {},
      ),
    ]) {
      await _pump(
        tester,
        (context) => CustomScrollView(slivers: slivers(context)),
      );
      final keys = tester
          .widgetList<OnlineCardRow>(find.byType(OnlineCardRow))
          .map((r) => r.key)
          .toSet();
      expect(keys, hasLength(2));
      await tester.pumpWidget(const SizedBox());
    }
  });
}
