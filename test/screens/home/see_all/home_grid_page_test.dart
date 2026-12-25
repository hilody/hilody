import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/home/home_limits.dart';
import 'package:hilody/src/library/state/home/home_see_all_list.dart';
import 'package:hilody/src/library/state/home/home_store_provider.dart';
import 'package:hilody/src/library/ui/collections/album_tile.dart';
import 'package:hilody/src/library/ui/collections/artist_tile.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/home/home_locations.dart';
import 'package:hilody/src/screens/home/ui/see_all/home_grid_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/home/state/fake_home_store.dart';
import '../../../support/app_harness.dart';

List<String> _albumKeys(int n) => [
  for (var i = 0; i < n; i++) AlbumKey('ed sheeran', 'divide $i').encode(),
];

List<String> _artistKeys(int n) => [
  for (var i = 0; i < n; i++) ArtistKey('artist $i').encode(),
];

/// The app at [location] with the Home store faked.
Future<ProviderContainer> _open(
  WidgetTester tester,
  FakeHomeStore store,
  String location, {
  double width = 400,
}) async {
  final container = await pumpHilodyApp(
    tester,
    width: width,
    height: 800,
    overrides: [
      homeStoreProvider.overrideWithValue(store),
      homeClockProvider.overrideWithValue(() => DateTime(2026, 12, 9, 12)),
    ],
  );
  container.read(routerProvider).go(location);
  await tester.pumpAndSettle();
  return container;
}

/// Takes the tree and the container down before the test ends.
Future<void> _end(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(const SizedBox());
  container.dispose();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _scrollToEnd(WidgetTester tester) async {
  final list = find.byType(Scrollable).first;
  for (var i = 0; i < 12; i++) {
    await tester.drag(list, const Offset(0, -1500));
    await tester.pumpAndSettle();
  }
}

void main() {
  late FakeHomeStore store;

  setUp(() => store = FakeHomeStore());
  tearDown(() => store.close());

  group('albums', () {
    testWidgets('at most 100 cards, the second page of 50 on scroll', (
      tester,
    ) async {
      store.albumKeys = _albumKeys(150);
      final container = await _open(tester, store, HomeLocations.albums);
      expect(find.byType(AlbumCard), findsWidgets);
      expect(store.calls.where((c) => c.startsWith('albumRows')), [
        'albumRows $homeSeeAllPage',
      ]);
      await _scrollToEnd(tester);
      expect(store.calls.where((c) => c.startsWith('albumRows')), [
        'albumRows $homeSeeAllPage',
        'albumRows $homeSeeAllPage',
      ]);
      final state = container.read(homeSeeAllAlbumsProvider);
      expect(state.keys, hasLength(homeSeeAllCap));
      expect(state.rows, hasLength(homeSeeAllCap));
      final keys = _albumKeys(150);
      expect(find.text('Album ${keys[homeSeeAllCap - 1]}'), findsOneWidget);
      expect(find.text('Album ${keys[homeSeeAllCap]}'), findsNothing);
      await _end(tester, container);
    });

    testWidgets('a failed second page keeps the cards; Retry loads it', (
      tester,
    ) async {
      store.albumKeys = _albumKeys(100);
      final container = await _open(tester, store, HomeLocations.albums);
      store.failWith = StateError('boom');
      await _scrollToEnd(tester);
      final retry = find.descendant(
        of: find.byType(KInlineNotice),
        matching: find.text('Try again'),
      );
      await tester.ensureVisible(retry);
      await tester.pump();
      expect(find.byType(AlbumCard), findsWidgets);
      expect(container.read(homeSeeAllAlbumsProvider).failed, isTrue);
      store.failWith = null;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.byType(KInlineNotice), findsNothing);
      expect(container.read(homeSeeAllAlbumsProvider).rows, hasLength(100));
      await _end(tester, container);
    });

    testWidgets('a card opens the album page and Back returns here', (
      tester,
    ) async {
      store.albumKeys = _albumKeys(3);
      final container = await _open(tester, store, HomeLocations.albums);
      await tester.tap(find.byType(AlbumCard).first);
      await tester.pumpAndSettle();
      final router = container.read(routerProvider);
      expect(router.state.uri.path, startsWith('/library/albums/'));
      expect(find.byType(HomeAlbumsPage), findsNothing);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(router.state.uri.toString(), HomeLocations.albums);
      expect(find.byType(HomeAlbumsPage), findsOneWidget);
      await _end(tester, container);
    });

    testWidgets('nothing listened to: the shelf sentence', (tester) async {
      final container = await _open(tester, store, HomeLocations.albums);
      expect(
        find.text('No albums from the library listened to yet.'),
        findsOneWidget,
      );
      await _end(tester, container);
    });

    testWidgets('a failed first read: message and retry', (tester) async {
      store.failWith = StateError('boom');
      final container = await _open(tester, store, HomeLocations.albums);
      expect(find.text('Could not load the list'), findsOneWidget);
      store
        ..failWith = null
        ..albumKeys = _albumKeys(2);
      await tester.tap(find.widgetWithText(KErrorAction, 'Try again'));
      await tester.pumpAndSettle();
      expect(find.byType(AlbumCard), findsNWidgets(2));
      await _end(tester, container);
    });
  });

  group('artists', () {
    testWidgets('the Artists grid: 100 on mobile, 160 on desktop', (
      tester,
    ) async {
      store.artistKeys = _artistKeys(5);
      final container = await _open(tester, store, HomeLocations.artists);
      final grid = tester.widget<KCollectionGrid>(find.byType(KCollectionGrid));
      expect(grid.mobileMinTileWidth, 100);
      expect(grid.desktopMinTileWidth, 160);
      expect(find.byType(ArtistCard), findsNWidgets(5));
      await _end(tester, container);
    });

    testWidgets('cards only: no album count or length from the light read', (
      tester,
    ) async {
      store.artistKeys = _artistKeys(2);
      final container = await _open(tester, store, HomeLocations.artists);
      expect(find.byType(ArtistTile), findsNothing);
      expect(find.textContaining('0 album'), findsNothing);
      expect(find.textContaining('0 min'), findsNothing);
      await _end(tester, container);
    });

    testWidgets('a card opens the artist page and Back returns here', (
      tester,
    ) async {
      store.artistKeys = _artistKeys(3);
      final container = await _open(tester, store, HomeLocations.artists);
      await tester.tap(find.byType(ArtistCard).first);
      await tester.pumpAndSettle();
      final router = container.read(routerProvider);
      expect(router.state.uri.path, startsWith('/library/artists/'));
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(router.state.uri.toString(), HomeLocations.artists);
      await _end(tester, container);
    });

    testWidgets('at most 100 cards over two pages', (tester) async {
      store.artistKeys = _artistKeys(130);
      final container = await _open(tester, store, HomeLocations.artists);
      await _scrollToEnd(tester);
      final state = container.read(homeSeeAllArtistsProvider);
      expect(state.keys, hasLength(homeSeeAllCap));
      expect(state.rows, hasLength(homeSeeAllCap));
      await _end(tester, container);
    });

    testWidgets('nothing listened to: the shelf sentence', (tester) async {
      final container = await _open(tester, store, HomeLocations.artists);
      expect(
        find.text('No artists from the library listened to yet.'),
        findsOneWidget,
      );
      await _end(tester, container);
    });
  });
}
