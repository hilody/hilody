import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/home/home_limits.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/home/home_see_all_list.dart';
import 'package:hilody/src/library/state/home/home_store_provider.dart';
import 'package:hilody/src/library/ui/menus/more_button.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/screens/home/ui/see_all/home_memories_page.dart';
import 'package:hilody/src/screens/home/ui/see_all/home_song_list_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/support/ticker_cover.dart';
import '../../../library/home/state/fake_home_store.dart';
import '../../../support/blocked_source_support.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/memory_settings_store.dart';

class _Host {
  _Host(this.store, this.playback, this.container);
  final FakeHomeStore store;
  final FakePlaybackCommands playback;
  final ProviderContainer container;
}

/// The Kí ức page (the song page the Mới thêm one shares) over a fake store.
Future<_Host> _pump(
  WidgetTester tester,
  FakeHomeStore store, {
  Widget Function(Widget)? wrap,
  double width = 400,
  double height = 800,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);
  final playback = FakePlaybackCommands();
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        homeStoreProvider.overrideWithValue(store),
        homeClockProvider.overrideWithValue(() => DateTime(2026, 12, 9, 12)),
        playbackCommandsProvider.overrideWithValue(playback),
        favoriteTrackIdsProvider.overrideWith((ref) => Stream.value(const {})),
        isCurrentTrackProvider.overrideWith((ref, id) => false),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        ...blockedSourceOverrides(),
      ],
      child: Builder(
        builder: (context) {
          container = ProviderScope.containerOf(context);
          return MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            locale: const Locale('en'),
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home:
                wrap?.call(const HomeMemoriesPage()) ??
                const HomeMemoriesPage(),
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Host(store, playback, container);
}

/// Takes the tree and the container down before the test ends (the Home
/// refresh keeps a cooldown timer, the database streams a zero one).
Future<void> _end(WidgetTester tester, _Host host) async {
  await tester.pumpWidget(const SizedBox());
  host.container.dispose();
  await tester.pump(const Duration(seconds: 1));
}

/// The bar button named [tooltip] (its tooltip is also its screen-reader name).
Finder _button(String tooltip) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == tooltip);

Finder _count(String text) => find.text(text);

void main() {
  late FakeHomeStore store;

  setUp(() => store = FakeHomeStore());
  tearDown(() => store.close());

  testWidgets('covering HomeSongListPage skips row builds', (t) async {
    final cover = TickerCover();
    store.memories = FakeHomeStore.ids(1, 7);
    final h = await _pump(t, store, wrap: cover.wrap);

    final ids = h.container.read(activeTrackListProvider);
    expect(ids, isNotEmpty);
    await expectNoRowBuilds(
      t,
      row: SongTile,
      host: HomeSongListPage,
      change: () => cover.value = false,
    );
    expect(h.container.read(activeTrackListProvider), isNull);
    cover.value = true;
    await t.pump();
    expect(h.container.read(activeTrackListProvider), same(ids));
    await _end(t, h);
  });

  testWidgets('1 row: the count says 1 song and the row plays', (tester) async {
    store.memories = FakeHomeStore.ids(7, 1);
    final host = await _pump(tester, store);
    expect(_count('1 song'), findsOneWidget);
    expect(find.byType(SongTile), findsOneWidget);
    await _end(tester, host);
  });

  testWidgets('the count is the capped total, not the loaded rows', (
    tester,
  ) async {
    // 5 000 songs exist; the read hands back the newest 100 (the cap).
    store.memories = FakeHomeStore.ids(1, 5000);
    final host = await _pump(tester, store);
    expect(_count('$homeSeeAllCap songs'), findsOneWidget);
    // Only the first page of rows is loaded (and fewer are built).
    expect(store.calls.where((c) => c.startsWith('infos')), [
      'infos $homeSeeAllPage',
    ]);
    await _end(tester, host);
  });

  testWidgets('a short list shows its exact count', (tester) async {
    store.memories = FakeHomeStore.ids(1, 37);
    final host = await _pump(tester, store);
    expect(_count('37 songs'), findsOneWidget);
    await _end(tester, host);
  });

  group('playing the capped list before page 2 is loaded', () {
    testWidgets('play starts every id from the first', (tester) async {
      store.memories = FakeHomeStore.ids(1, 100);
      final host = await _pump(tester, store);
      await tester.tap(_button('Play'));
      await tester.pump();
      final call = host.playback.calls.single as PlayTracksCall;
      expect(call.tracks, hasLength(100));
      expect(call.tracks.first, const TrackId(1));
      expect(call.tracks.last, const TrackId(100));
      expect(call.startIndex, isNull);
      expect(call.shuffle, isFalse);
      await _end(tester, host);
    });

    testWidgets('shuffle takes every id, not the loaded rows', (tester) async {
      store.memories = FakeHomeStore.ids(1, 100);
      final host = await _pump(tester, store);
      await tester.tap(_button('Shuffle'));
      await tester.pump();
      final call = host.playback.calls.single as PlayTracksCall;
      expect(call.tracks, hasLength(100));
      expect(call.shuffle, isTrue);
      await _end(tester, host);
    });

    testWidgets('a row plays the whole list from that row, as Home', (
      tester,
    ) async {
      store.memories = FakeHomeStore.ids(1, 100);
      final host = await _pump(tester, store);
      await tester.tap(find.text('Secret title 3'));
      await tester.pump();
      final call = host.playback.calls.single as PlayTracksCall;
      expect(call.tracks, hasLength(100));
      expect(call.startIndex, 2);
      final tile = tester.widget<SongTile>(find.byType(SongTile).first);
      expect(tile.playContext.kind, PlayContextKind.home);
      expect(tile.playContext.ref, 'memories');
      expect(tile.playContext.label, 'Memories');
      await _end(tester, host);
    });
  });

  testWidgets('every row has its ⋮ menu', (tester) async {
    store.memories = FakeHomeStore.ids(1, 3);
    final host = await _pump(tester, store);
    expect(find.byType(LibraryMoreButton), findsNWidgets(3));
    await _end(tester, host);
  });

  testWidgets('the second page loads when the list is scrolled to its end', (
    tester,
  ) async {
    store.memories = FakeHomeStore.ids(1, 100);
    final host = await _pump(tester, store);
    expect(find.text('Secret title 80'), findsNothing);
    final list = find.byType(Scrollable).first;
    for (var i = 0; i < 6; i++) {
      await tester.drag(list, const Offset(0, -800));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(store.calls.where((c) => c.startsWith('infos')), [
      'infos $homeSeeAllPage',
      'infos $homeSeeAllPage',
    ]);
    await tester.drag(list, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Secret title 100'), findsOneWidget);
    await _end(tester, host);
  });

  testWidgets('empty: the shelf sentence and no bar', (tester) async {
    store.memories = [];
    final host = await _pump(tester, store);
    expect(
      find.text('You did not listen to anything around this day last year.'),
      findsOneWidget,
    );
    expect(_button('Play'), findsNothing);
    expect(_button('Shuffle'), findsNothing);
    expect(_count('0 songs'), findsNothing);
    await _end(tester, host);
  });

  testWidgets('the id list failing: message and a retry that reads again', (
    tester,
  ) async {
    store.failWith = StateError('boom');
    final host = await _pump(tester, store);
    expect(find.text('Could not load the list'), findsOneWidget);
    store
      ..failWith = null
      ..memories = FakeHomeStore.ids(1, 2);
    await tester.tap(find.widgetWithText(KErrorAction, 'Try again'));
    await tester.pumpAndSettle();
    expect(find.byType(SongTile), findsNWidgets(2));
    await _end(tester, host);
  });

  testWidgets('a failed second page keeps the rows; Retry loads it', (
    tester,
  ) async {
    store.memories = FakeHomeStore.ids(1, 100);
    final host = await _pump(tester, store);
    store.failWith = StateError('boom');
    final list = find.byType(Scrollable).first;
    for (var i = 0; i < 8; i++) {
      await tester.drag(list, const Offset(0, -800));
      await tester.pumpAndSettle();
    }
    final retry = find.descendant(
      of: find.byType(KInlineNotice),
      matching: find.text('Try again'),
    );
    await tester.ensureVisible(retry);
    await tester.pump();
    expect(find.byType(SongTile), findsWidgets);
    store.failWith = null;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.byType(KInlineNotice), findsNothing);
    expect(
      host.container.read(homeSeeAllMemoriesProvider).rows,
      hasLength(100),
    );
    await _end(tester, host);
  });

  testWidgets('the empty and failed states are live regions', (tester) async {
    final handle = tester.ensureSemantics();
    store.memories = [];
    var host = await _pump(tester, store);
    final empty = find.text(
      'You did not listen to anything around this day last year.',
    );
    expect(tester.getSemantics(empty).flagsCollection.isLiveRegion, isTrue);
    await _end(tester, host);

    store.failWith = StateError('boom');
    host = await _pump(tester, store);
    expect(
      tester
          .getSemantics(find.text('Could not load the list'))
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
    await _end(tester, host);
    handle.dispose();
  });

  testWidgets('200 % text does not overflow', (tester) async {
    store.memories = FakeHomeStore.ids(1, 2);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final host = await _pump(tester, store);
    expect(tester.takeException(), isNull);
    await _end(tester, host);
  });

  testWidgets('registers its ids for Ctrl+A and clears them on leave', (
    tester,
  ) async {
    store.memories = FakeHomeStore.ids(1, 100);
    final host = await _pump(tester, store);
    expect(host.container.read(activeTrackListProvider), hasLength(100));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(host.container.read(librarySelectionProvider).ids, hasLength(100));

    // Covering the page clears the active list; returning restores it.
    final nav = Navigator.of(tester.element(find.byType(HomeMemoriesPage)));
    nav.push<void>(MaterialPageRoute(builder: (_) => const SizedBox()));
    await tester.pumpAndSettle();
    expect(host.container.read(activeTrackListProvider), isNull);

    nav.pop();
    await tester.pumpAndSettle();
    expect(host.container.read(activeTrackListProvider), hasLength(100));
    await _end(tester, host);
  });
}
