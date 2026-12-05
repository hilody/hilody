import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/rows/online_card_open.dart';
import 'package:kanaru/src/online/ui/rows/online_card_tile.dart';
import 'package:kanaru/src/online/ui/rows/online_song_row.dart';
import 'package:kanaru/src/online/ui/rows/online_top_result_card.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../online_ui_support.dart' show sourceId;
import '../results_test_support.dart'
    show albumCard, artistCard, playlistCard, searchKey;

const _caps = OnlineCapabilities(album: true, artist: true, playlist: true);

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
        theme: buildKanaruTheme(brightness: Brightness.light),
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

    test('album and artist cards open their page when declared', () {
      expect(
        onlineCardPage(card(OnlineCardKind.album, 'a/b'), sourceId, _caps),
        '/online/source/$sourceId/album/a%2Fb',
      );
      expect(
        onlineCardPage(card(OnlineCardKind.artist), sourceId, _caps),
        '/online/source/$sourceId/artist/x',
      );
    });

    test('nothing for a track, a playlist, a missing script or a bad id', () {
      expect(onlineCardPage(card(OnlineCardKind.track), sourceId, _caps), null);
      expect(
        onlineCardPage(card(OnlineCardKind.playlist), sourceId, _caps),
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
      (_) => const _Cell(OnlineCardTile(card: albumCard, installId: sourceId)),
      extras: extras,
    );
    await tester.tap(find.text('After Hours'));
    await tester.pumpAndSettle();
    expect(find.text('page album'), findsOneWidget);
    expect(extras, ['After Hours']);
  });

  testWidgets('an artist tile opens the artist page', (tester) async {
    await _pump(
      tester,
      (_) => const _Cell(OnlineCardTile(card: artistCard, installId: sourceId)),
    );
    await tester.tap(find.text('Dua Lipa'));
    await tester.pumpAndSettle();
    expect(find.text('page artist'), findsOneWidget);
  });

  testWidgets('a playlist tile and a tile of a plugin without the script do '
      'nothing', (tester) async {
    await _pump(
      tester,
      (_) =>
          const _Cell(OnlineCardTile(card: playlistCard, installId: sourceId)),
    );
    await tester.tap(find.text("Today's Top Hits"));
    await tester.pumpAndSettle();
    expect(find.textContaining('page '), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      (_) => const _Cell(OnlineCardTile(card: albumCard, installId: sourceId)),
      caps: const OnlineCapabilities(),
    );
    await tester.tap(find.text('After Hours'));
    await tester.pumpAndSettle();
    expect(find.textContaining('page '), findsNothing);
  });

  testWidgets('the top result card of an album opens the page; no button', (
    tester,
  ) async {
    await _pump(
      tester,
      (_) => OnlineCardOpen(
        card: albumCard,
        installId: sourceId,
        builder: (_, onOpen) => OnlineTopResultCard(
          installId: 'inst',
          card: albumCard,
          onOpen: onOpen,
        ),
      ),
    );
    expect(find.text('Phát'), findsNothing);
    await tester.tap(find.text('After Hours'));
    await tester.pumpAndSettle();
    expect(find.text('page album'), findsOneWidget);
  });

  testWidgets('a non-track row opens its page, a playlist row does not', (
    tester,
  ) async {
    await _pump(
      tester,
      (_) => const OnlineSongRow(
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
      (_) => const OnlineSongRow(
        card: playlistCard,
        listKey: SearchListKey(searchKey),
      ),
    );
    await tester.tap(find.text("Today's Top Hits"));
    await tester.pumpAndSettle();
    expect(find.textContaining('page '), findsNothing);
  });
}
