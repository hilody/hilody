import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/screens/now_playing/ui/favorite_button.dart';
import 'package:hilody_ui/hilody_ui.dart' show SelectionRow;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../database/support/test_db.dart';
import '../../library/browse/support/library_fixture.dart';
import '../../library/ui/membership/membership_invariant.dart';
import '../../playback/support/ui_host.dart';
import '../../support/async_settle.dart';
import '../../support/fake_favorites.dart';
import '../../support/icon_button_finders.dart';

/// Every write waits for [done] of its own, so a test decides when it ends.
// reuse-ok: test-fake: scenario double: one completer per write, so a test ends each write on its own
class _SlowFavorites implements FavoritesController {
  final calls = <TrackId>[];
  final done = <Completer<void>>[];

  @override
  Future<void> setFavorite(List<TrackId> tracks, bool favorite) {
    calls.addAll(tracks);
    final c = Completer<void>();
    done.add(c);
    return c.future;
  }

  @override
  Future<List<TrackId>> removeFavorites(List<TrackId> tracks) =>
      setFavorite(tracks, false).then((_) => List.of(tracks));

  @override
  Future<void> toggle(TrackId track) => setFavorite([track], true);
}

void main() {
  testWidgets('shows an empty heart, fills it after a tap, empties it again', (
    tester,
  ) async {
    late UiHost host;
    host = await pumpWithPlayer(
      tester,
      Builder(builder: (_) => const SizedBox()),
      play: false,
    );
    final id = host.h.tracks.first;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: host.container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: FavoriteButton(trackId: id)),
        ),
      ),
    );
    await settleIo(tester);
    expect(byIconButton('Add to favorites'), findsOneWidget);
    expect(host.container.read(isFavoriteProvider(id)), isFalse);

    await tester.tap(find.byType(FavoriteButton));
    await settleIo(tester);
    expect(host.container.read(isFavoriteProvider(id)), isTrue);
    expect(byIconButton('Remove from favorites'), findsOneWidget);

    await tester.tap(find.byType(FavoriteButton));
    await settleIo(tester);
    expect(host.container.read(isFavoriteProvider(id)), isFalse);
    expect(byIconButton('Add to favorites'), findsOneWidget);
  });

  testWidgets('a failed write shows a message and the heart stays empty', (
    tester,
  ) async {
    final host = await pumpWithPlayer(
      tester,
      Builder(builder: (_) => const SizedBox()),
      play: false,
      overrides: [
        favoritesControllerProvider.overrideWithValue(
          FakeFavorites.recording()..failure = StateError('write failed'),
        ),
      ],
    );
    final id = host.h.tracks.first;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: host.container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: FavoriteButton(trackId: id)),
        ),
      ),
    );
    await settleIo(tester);
    await tester.tap(find.byType(FavoriteButton));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Could not change favorites'), findsOneWidget);
    expect(byIconButton('Add to favorites'), findsOneWidget);
  });

  Future<(UiHost, _SlowFavorites)> pumpSlow(WidgetTester tester) async {
    final slow = _SlowFavorites();
    final host = await pumpWithPlayer(
      tester,
      Builder(builder: (_) => const SizedBox()),
      play: false,
      overrides: [favoritesControllerProvider.overrideWithValue(slow)],
    );
    return (host, slow);
  }

  Future<void> show(WidgetTester tester, UiHost host, TrackId id) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: host.container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: FavoriteButton(trackId: id)),
        ),
      ),
    );
    await settleIo(tester);
  }

  testWidgets('a tap while a write runs is ignored, a later one goes', (
    tester,
  ) async {
    final (host, slow) = await pumpSlow(tester);
    await show(tester, host, host.h.tracks.first);
    await tester.tap(find.byType(FavoriteButton));
    await tester.tap(find.byType(FavoriteButton));
    await settleIo(tester, rounds: 1);
    expect(slow.calls, hasLength(1));
    slow.done.first.complete();
    await tester.pump();
    await tester.tap(find.byType(FavoriteButton));
    await settleIo(tester, rounds: 1);
    expect(slow.calls, hasLength(2));
    slow.done.last.complete();
    await tester.pump();
  });

  testWidgets('the end of the old track write does not free the new one', (
    tester,
  ) async {
    final (host, slow) = await pumpSlow(tester);
    final (a, b) = (host.h.tracks[0], host.h.tracks[1]);
    await show(tester, host, a);
    await tester.tap(find.byType(FavoriteButton));
    await settleIo(tester, rounds: 1);
    await show(tester, host, b);
    await tester.tap(find.byType(FavoriteButton));
    await settleIo(tester, rounds: 1);
    expect(slow.calls, [a, b]);
    slow.done.first.complete(); // the write of the first track ends late
    await tester.pump();
    await tester.tap(find.byType(FavoriteButton)); // b's write still runs
    await settleIo(tester, rounds: 1);
    expect(slow.calls, [a, b]);
    slow.done.last.complete();
    await tester.pump();
  });

  testWidgets(
    'online song: tapping heart ON announces library; tapping OFF asks, Cancel keeps filled, check ON removes with Undo',
    (tester) async {
      final host = await pumpWithPlayer(
        tester,
        Builder(builder: (_) => const SizedBox()),
        play: false,
      );
      final remoteSrc = await addSource(
        host.h.db,
        kind: SourceKind.plugin,
        name: 'Audius',
        root: 'audius',
      );
      final remoteId = TrackId(
        await addLibraryTrack(
          host.h.db,
          source: remoteSrc,
          locator: 'np-remote',
          title: 'Blinding Lights',
          artists: ['The Weeknd'],
          status: TrackStatus.remote,
        ),
      );

      await show(tester, host, remoteId);
      expect(byIconButton('Add to favorites'), findsOneWidget);

      // Tap ON -> sets favorite + in_library = 1 + shows toast.
      await tester.tap(find.byType(FavoriteButton));
      await settleIo(tester);
      expect(byIconButton('Remove from favorites'), findsOneWidget);
      expect(find.text('Added to Favorites and library'), findsOneWidget);
      var row = await (host.h.db.select(
        host.h.db.tracks,
      )..where((t) => t.id.equals(remoteId.value))).getSingle();
      expect(row.inLibrary, 1);

      // Tap OFF -> opens dialog; Cancel leaves heart filled and in library.
      await tester.tap(find.byType(FavoriteButton));
      await settleIo(tester);
      expect(find.text('Remove from Favorites?'), findsOneWidget);
      expect(
        find.text('“Blinding Lights” will no longer be in Favorites.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await settleIo(tester);
      expect(byIconButton('Remove from favorites'), findsOneWidget);
      expect(host.container.read(isFavoriteProvider(remoteId)), isTrue);

      // Tap OFF -> check ON -> removes from Favorites and library; Undo restores.
      await tester.tap(find.byType(FavoriteButton));
      await settleIo(tester);
      await tester.tap(find.byType(SelectionRow));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Remove from library'),
      );
      await settleIo(tester, andSettle: true);
      expect(byIconButton('Add to favorites'), findsOneWidget);
      row = await (host.h.db.select(
        host.h.db.tracks,
      )..where((t) => t.id.equals(remoteId.value))).getSingle();
      expect(row.inLibrary, 0);
      expect(
        find.text('Removed “Blinding Lights” from Favorites and library'),
        findsOneWidget,
      );
      await expectLibraryMembershipInvariant(host.h.db);

      await tester.tap(find.text('Undo'));
      await pumpUntil(
        tester,
        () => host.container.read(isFavoriteProvider(remoteId)),
        what: 'favorite restored after Undo',
      );
      expect(byIconButton('Remove from favorites'), findsOneWidget);
      row = await (host.h.db.select(
        host.h.db.tracks,
      )..where((t) => t.id.equals(remoteId.value))).getSingle();
      expect(row.inLibrary, 1);
      await expectLibraryMembershipInvariant(host.h.db);
    },
  );
}
