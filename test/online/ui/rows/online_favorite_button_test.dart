import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/data/playlists/playlist_repository.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/ui/rows/online_favorite_button.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../library/ui/membership/membership_invariant.dart';
import '../../../support/async_settle.dart';
import '../../../support/fake_favorites.dart';
import '../../../support/hilody_ui_finders.dart';
import '../../../plugins/data/store_test_support.dart';
import '../../match/match_fakes.dart';
import '../../match/view_only_env.dart';
import '../../tracks/tracks_test_support.dart';
import '../online_ui_support.dart' show audius, sourceId;
import '../menus/menu_support.dart' show CountingWriter;
import '../../../../integration_test/support/online_rig_favorites.dart';

const _card = OnlineCard(
  kind: OnlineCardKind.track,
  id: 'blinding-lights',
  title: 'Blinding Lights',
  artist: 'The Weeknd',
);

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

SemanticsFinder get _heartOn => byToggledState(_en.libraryFavoriteLabel);
SemanticsFinder get _heartOff =>
    byToggledState(_en.libraryFavoriteLabel, on: false);

class _DbEnv {
  _DbEnv(this.db, this.rows, this.writer, this.installId, this.pluginRow);

  final AppDatabase db;
  final PluginRows rows;
  final OnlineTrackWriter writer;
  final String installId;
  final PluginRow pluginRow;

  static Future<_DbEnv> open(WidgetTester tester) async {
    late AppDatabase db;
    late PluginRows rows;
    late String installId;
    late PluginRow pluginRow;
    late OnlineTrackWriter writer;
    await tester.runAsync(() async {
      db = openTestDb();
      rows = PluginRows(db, clock: () => 1000);
      installId = testInstallId();
      pluginRow = await installStreaming(rows, installId: installId);
      writer = OnlineTrackWriter(
        db,
        rows,
        configOf(db, rows),
        storageOf(db),
        now: () => 1000,
      );
    });
    addTearDown(db.close);
    return _DbEnv(db, rows, writer, installId, pluginRow);
  }

  List<Override> get overrides => [
    appDatabaseProvider.overrideWithValue(db),
    pluginRowsProvider.overrideWithValue(rows),
    installedPluginProvider(installId).overrideWithValue(AsyncData(pluginRow)),
    onlineTrackWriterProvider.overrideWithValue(writer),
    libraryMembershipProvider.overrideWithValue(MembershipRepository(db)),
    favoritesControllerProvider.overrideWithValue(
      FavoritesRepository(db, now: () => 2000),
    ),
  ];

  Future<bool> isInLibrary(WidgetTester tester, String locator) async {
    final row = await tester.runAsync(
      () => db
          .customSelect(
            'SELECT in_library FROM tracks WHERE locator = ?',
            variables: [Variable.withString(locator)],
          )
          .getSingleOrNull(),
    );
    return row?.read<int>('in_library') == 1;
  }

  Future<bool> isFavorite(WidgetTester tester, String locator) async {
    final row = await tester.runAsync(
      () => db
          .customSelect(
            'SELECT 1 FROM playlist_entries e '
            'JOIN playlists p ON p.id = e.playlist_id '
            'JOIN tracks t ON t.id = e.track_id '
            'WHERE p.uid = ? AND p.deleted_at IS NULL '
            'AND e.deleted_at IS NULL AND t.locator = ?',
            variables: [
              Variable.withString(favoritesPlaylistUid),
              Variable.withString(locator),
            ],
          )
          .getSingleOrNull(),
    );
    return row != null;
  }
}

Future<ProviderContainer> _pumpButton(
  WidgetTester tester, {
  required String installId,
  required List<Override> overrides,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = const Size(412, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: overrides,
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: OnlineFavoriteButton(installId: installId, card: _card),
          ),
        ),
      ),
    ),
  );
  await settleIo(tester, andSettle: true);
  return container;
}

void main() {
  group('a view-only source', () {
    Future<ViewOnlyEnv> open(WidgetTester tester) async {
      final env = (await tester.runAsync(ViewOnlyEnv.open))!;
      addTearDown(env.db.close);
      return env;
    }

    Future<void> press(WidgetTester tester) async {
      await tester.tap(find.byType(KIconButton));
      await settleIo(tester, andSettle: true);
    }

    Future<bool> favorite(WidgetTester tester, ViewOnlyEnv env) async =>
        (await tester.runAsync(() => env.store.watchFavorites(env.info).first))!
            .contains(_card.id);

    testWidgets('saves the version, once for a double press, with Undo', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        final env = await open(tester);
        // A version on YouTube, not yet in Favorites or the library.
        final version = (await tester.runAsync(() => env.remember(_card.id)))!;
        await _pumpButton(
          tester,
          installId: env.info,
          overrides: env.overrides,
        );

        await tester.tap(find.byType(KIconButton));
        await tester.tap(find.byType(KIconButton));
        await settleIo(tester, andSettle: false);
        expect(env.matcher.lookups, hasLength(1));
        expect(_heartOff, findsOneWidget);

        env.matcher.lookups.single.answer(Matched(version));
        await settleIo(tester, andSettle: true);

        expect(_heartOn, findsOneWidget);
        expect(
          find.text(_en.onlineMatchFavoriteAdded('YouTube')),
          findsOneWidget,
        );
        expect(await favorite(tester, env), isTrue);
        expect(await tester.runAsync(env.infoTracks), 0);

        await tester.tap(find.text(_en.libraryMenuUndo));
        await settleIo(tester, andSettle: true);

        expect(_heartOff, findsOneWidget);
        expect(await favorite(tester, env), isFalse);
        await tester.runAsync(() => expectLibraryMembershipInvariant(env.db));
      } finally {
        handle.dispose();
      }
    });

    testWidgets('Undo leaves the playlist the song was put in meanwhile', (
      tester,
    ) async {
      final env = await open(tester);
      final version = (await tester.runAsync(() => env.remember(_card.id)))!;
      await _pumpButton(tester, installId: env.info, overrides: env.overrides);
      await tester.tap(find.byType(KIconButton));
      await settleIo(tester);
      env.matcher.lookups.single.answer(Matched(version));
      await settleIo(tester, andSettle: true);

      final lists = PlaylistRepository(env.db, now: () => 3000);
      final uid = (await tester.runAsync(
        () => lists.createPlaylist(name: 'Mix', tracks: [version]),
      ))!;
      await tester.tap(find.text(_en.libraryMenuUndo));
      await settleIo(tester, andSettle: true);

      expect(await favorite(tester, env), isFalse);
      final mix = await tester.runAsync(() => lists.loadPlaylist(uid));
      expect([for (final e in mix!.entries) e.info.id], [version]);
      await tester.runAsync(() => expectLibraryMembershipInvariant(env.db));
    });

    testWidgets('a version liked elsewhere meanwhile: no Undo that would take '
        'it out', (tester) async {
      final env = await open(tester);
      final version = (await tester.runAsync(() => env.remember(_card.id)))!;
      await _pumpButton(tester, installId: env.info, overrides: env.overrides);
      await tester.tap(find.byType(KIconButton));
      await settleIo(tester);
      await tester.runAsync(
        () => FavoritesRepository(
          env.db,
          now: () => 2000,
        ).setFavorite([version], true),
      );
      env.matcher.lookups.single.answer(Matched(version));
      await settleIo(tester, andSettle: true);

      expect(
        find.text(_en.onlineMatchFavoriteAdded('YouTube')),
        findsOneWidget,
      );
      expect(find.text(_en.libraryMenuUndo), findsNothing);
      expect(await favorite(tester, env), isTrue);
    });

    testWidgets('the sheet closed: the heart stays empty, without a notice', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        final env = await open(tester);
        await _pumpButton(
          tester,
          installId: env.info,
          overrides: env.overrides,
        );
        await tester.tap(find.byType(KIconButton));
        await settleIo(tester, andSettle: false);
        env.matcher.lookups.single.answer(
          Unsure([version(env.yt, 'Hello', ms: 260000)]),
        );
        await settleIo(tester, andSettle: true);

        await tester.tapAt(const Offset(5, 5));
        await settleIo(tester, andSettle: true);

        expect(_heartOff, findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        expect(await favorite(tester, env), isFalse);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('follows the remembered version, and takes it out without a '
        'lookup when its source is gone', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        final env = await open(tester);
        // Both versions are written before anything listens: a lookup's save
        // is several transactions, which deadlock in runAsync once the heart
        // watches the database from the fake zone.
        final (other, liked) = (await tester.runAsync(() async {
          final other = await env.remember(_card.id, version: 'v2');
          final liked = await env.remember(_card.id);
          await FavoritesRepository(
            env.db,
            now: () => 2000,
          ).setFavorite([liked], true);
          return (other, liked);
        }))!;
        // One statement, so the switch is safe while the heart watches.
        Future<void> switchTo(TrackId version) => tester.runAsync(
          () => env.db.customUpdate(
            'UPDATE play_matches SET track_uid = '
            '(SELECT uid FROM tracks WHERE id = ?) WHERE item_id = ?',
            variables: [
              Variable.withInt(version.value),
              Variable.withString(_card.id),
            ],
            updates: {env.db.playMatches},
          ),
        );
        await _pumpButton(
          tester,
          installId: env.info,
          overrides: env.overrides,
        );
        // Liked from another screen.
        expect(_heartOn, findsOneWidget);

        // Another version is not a favorite.
        await switchTo(other);
        await settleIo(tester, andSettle: true);
        expect(_heartOff, findsOneWidget);
        await switchTo(liked);
        await settleIo(tester, andSettle: true);
        expect(_heartOn, findsOneWidget);

        await tester.runAsync(() => env.rows.remove(env.yt));
        await press(tester);
        // The song is in the library too: the usual question.
        await tester.tap(find.text(_en.libraryFavoriteRemove));
        await settleIo(tester, andSettle: true);

        expect(_heartOff, findsOneWidget);
        expect(env.matcher.lookups, isEmpty);
        expect(find.text(_en.onlineMatchChoose), findsNothing);
      } finally {
        handle.dispose();
      }
    });
  });

  group('OnlineFavoriteButton library flows', () {
    testWidgets('heart on adds to Favorites and library and announces both', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        final env = await _DbEnv.open(tester);
        await _pumpButton(
          tester,
          installId: env.installId,
          overrides: env.overrides,
        );
        expect(_heartOff, findsOneWidget);

        await tester.tap(find.byType(KIconButton));
        await settleIo(tester, andSettle: true);

        expect(_heartOn, findsOneWidget);
        expect(find.text(_en.libraryFavoriteAddedWithLibrary), findsOneWidget);
        expect(await env.isFavorite(tester, _card.id), isTrue);
        expect(await env.isInLibrary(tester, _card.id), isTrue);
        await tester.runAsync(() => expectLibraryMembershipInvariant(env.db));
      } finally {
        handle.dispose();
      }
    });

    testWidgets('heart on for a song already in the library stays quiet', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        final env = await _DbEnv.open(tester);
        await tester.runAsync(
          () => env.writer.addToLibrary(env.installId, [_card]),
        );
        await _pumpButton(
          tester,
          installId: env.installId,
          overrides: env.overrides,
        );
        expect(_heartOff, findsOneWidget);

        await tester.tap(find.byType(KIconButton));
        await settleIo(tester, andSettle: true);

        expect(_heartOn, findsOneWidget);
        expect(find.text(_en.libraryFavoriteAddedWithLibrary), findsNothing);
        expect(await env.isFavorite(tester, _card.id), isTrue);
        expect(await env.isInLibrary(tester, _card.id), isTrue);
        await tester.runAsync(() => expectLibraryMembershipInvariant(env.db));
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
      'heart off asks first and cancel restores filled heart with no write',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          final env = await _DbEnv.open(tester);
          await tester.runAsync(() async {
            final ids = await env.writer.upsertCards(env.installId, [_card]);
            await FavoritesRepository(
              env.db,
              now: () => 2000,
            ).setFavorite(ids, true);
          });
          await _pumpButton(
            tester,
            installId: env.installId,
            overrides: env.overrides,
          );
          expect(_heartOn, findsOneWidget);

          await tester.tap(find.byType(KIconButton));
          await settleIo(tester, andSettle: true);

          expect(find.text(_en.libraryUnfavoriteTitleOne), findsOneWidget);
          expect(find.text(_en.libraryUnfavoriteAlsoRemoveOne), findsOneWidget);

          await tester.tap(find.text('Cancel'));
          await settleIo(tester, andSettle: true);

          expect(find.text(_en.libraryUnfavoriteTitleOne), findsNothing);
          expect(_heartOn, findsOneWidget);
          expect(await env.isFavorite(tester, _card.id), isTrue);
          expect(await env.isInLibrary(tester, _card.id), isTrue);
          await tester.runAsync(() => expectLibraryMembershipInvariant(env.db));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'heart off with check off removes only Favorites and keeps library',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          final env = await _DbEnv.open(tester);
          await tester.runAsync(() async {
            final ids = await env.writer.upsertCards(env.installId, [_card]);
            await FavoritesRepository(
              env.db,
              now: () => 2000,
            ).setFavorite(ids, true);
          });
          await _pumpButton(
            tester,
            installId: env.installId,
            overrides: env.overrides,
          );

          await tester.tap(find.byType(KIconButton));
          await settleIo(tester, andSettle: true);
          await tester.tap(find.text(_en.libraryFavoriteRemove));
          await settleIo(tester, andSettle: true);

          expect(_heartOff, findsOneWidget);
          expect(find.text(_en.onlineFavoriteRemoved), findsOneWidget);
          expect(find.text(_en.libraryMenuUndo), findsNothing);
          expect(await env.isFavorite(tester, _card.id), isFalse);
          expect(await env.isInLibrary(tester, _card.id), isTrue);
          await tester.runAsync(() => expectLibraryMembershipInvariant(env.db));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'heart off with check on removes from library and Undo restores both',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          final env = await _DbEnv.open(tester);
          await tester.runAsync(() async {
            final ids = await env.writer.upsertCards(env.installId, [_card]);
            await FavoritesRepository(
              env.db,
              now: () => 2000,
            ).setFavorite(ids, true);
          });
          await _pumpButton(
            tester,
            installId: env.installId,
            overrides: env.overrides,
          );

          await tester.tap(find.byType(KIconButton));
          await settleIo(tester, andSettle: true);

          await tester.tap(find.text(_en.libraryUnfavoriteAlsoRemoveOne));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
          await settleIo(tester, andSettle: true);

          expect(_heartOff, findsOneWidget);
          expect(
            find.text(_en.libraryUnfavoritedAndRemovedOne(_card.title)),
            findsOneWidget,
          );
          expect(find.text(_en.libraryMenuUndo), findsOneWidget);
          expect(await env.isFavorite(tester, _card.id), isFalse);
          expect(await env.isInLibrary(tester, _card.id), isFalse);
          await tester.runAsync(() => expectLibraryMembershipInvariant(env.db));

          await tester.tap(find.text(_en.libraryMenuUndo));
          await settleIo(tester, andSettle: true);

          expect(_heartOn, findsOneWidget);
          expect(await env.isFavorite(tester, _card.id), isTrue);
          expect(await env.isInLibrary(tester, _card.id), isTrue);
          await tester.runAsync(() => expectLibraryMembershipInvariant(env.db));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'unfavorite dialog stays usable at text scale 2.0 with no overflow',
      (tester) async {
        final env = await _DbEnv.open(tester);
        await tester.runAsync(() async {
          final ids = await env.writer.upsertCards(env.installId, [_card]);
          await FavoritesRepository(
            env.db,
            now: () => 2000,
          ).setFavorite(ids, true);
        });
        await _pumpButton(
          tester,
          installId: env.installId,
          overrides: env.overrides,
          textScale: 2.0,
        );

        await tester.tap(find.byType(KIconButton));
        await settleIo(tester, andSettle: true);

        expect(tester.takeException(), isNull);
        expect(find.text(_en.libraryUnfavoriteTitleOne), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.text(_en.libraryFavoriteRemove), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await settleIo(tester, andSettle: true);
        expect(find.text(_en.libraryUnfavoriteTitleOne), findsNothing);
      },
    );
  });

  group('OnlineFavoriteButton unknown state', () {
    testWidgets(
      'never-emitting favourites stream disables heart and tap writes nothing',
      (tester) async {
        final controller = StreamController<Set<String>>();
        addTearDown(controller.close);
        final writer = CountingWriter();
        final favorites = FakeFavorites();
        await _pumpButton(
          tester,
          installId: sourceId,
          overrides: [
            installedPluginProvider(sourceId)
                .overrideWithValue(AsyncData(audius())),
            onlineCapabilitiesProvider(sourceId).overrideWithValue(null),
            onlineFavoriteLocatorsProvider(sourceId)
                .overrideWith((ref) => controller.stream),
            onlineTrackWriterProvider.overrideWithValue(writer),
            favoritesControllerProvider.overrideWithValue(favorites),
          ],
        );

        final button = tester.widget<KIconButton>(find.byType(KIconButton));
        expect(button.onPressed, isNull);
        expect(button.selected, isFalse);

        await tester.tap(find.byType(KIconButton));
        await tester.pump();
        expect(writer.written, isEmpty);
        expect(favorites.calls, isEmpty);
      },
    );

    testWidgets(
      'erroring favourites stream disables heart and tap writes nothing',
      (tester) async {
        final writer = CountingWriter();
        final favorites = FakeFavorites();
        await _pumpButton(
          tester,
          installId: sourceId,
          overrides: [
            installedPluginProvider(sourceId)
                .overrideWithValue(AsyncData(audius())),
            onlineCapabilitiesProvider(sourceId).overrideWithValue(null),
            onlineFavoriteLocatorsProvider(sourceId).overrideWith(
              (ref) => Stream<Set<String>>.error(StateError('db')),
            ),
            onlineTrackWriterProvider.overrideWithValue(writer),
            favoritesControllerProvider.overrideWithValue(favorites),
          ],
        );

        final button = tester.widget<KIconButton>(find.byType(KIconButton));
        expect(button.onPressed, isNull);
        expect(button.selected, isFalse);

        await tester.tap(find.byType(KIconButton));
        await tester.pump();
        expect(writer.written, isEmpty);
        expect(favorites.calls, isEmpty);
      },
    );

    testWidgets(
      'stream error after prior data disables heart and tap writes nothing',
      (tester) async {
        final controller = StreamController<Set<String>>();
        addTearDown(controller.close);
        final writer = CountingWriter();
        final favorites = FakeFavorites();
        await _pumpButton(
          tester,
          installId: sourceId,
          overrides: [
            installedPluginProvider(sourceId)
                .overrideWithValue(AsyncData(audius())),
            onlineCapabilitiesProvider(sourceId).overrideWithValue(null),
            onlineFavoriteLocatorsProvider(sourceId)
                .overrideWith((ref) => controller.stream),
            onlineTrackWriterProvider.overrideWithValue(writer),
            favoritesControllerProvider.overrideWithValue(favorites),
          ],
        );

        controller.add({_card.id});
        await tester.pumpAndSettle();
        expect(
          tester.widget<KIconButton>(find.byType(KIconButton)).onPressed,
          isNotNull,
        );

        controller.addError(StateError('db lost'));
        await tester.pumpAndSettle();
        final button = tester.widget<KIconButton>(find.byType(KIconButton));
        expect(button.onPressed, isNull);

        await tester.tap(find.byType(KIconButton));
        await tester.pump();
        expect(writer.written, isEmpty);
        expect(favorites.calls, isEmpty);
      },
    );

    testWidgets(
      'heart stays disabled while installedPluginProvider is loading or errored',
      (tester) async {
        final writer = CountingWriter();
        final favorites = FakeFavorites();
        final plugins = StreamController<List<PluginRow>>();
        addTearDown(plugins.close);
        await _pumpButton(
          tester,
          installId: sourceId,
          overrides: [
            installedPluginsProvider.overrideWith((ref) => plugins.stream),
            onlineTrackWriterProvider.overrideWithValue(writer),
            favoritesControllerProvider.overrideWithValue(favorites),
          ],
        );

        expect(
          tester.widget<KIconButton>(find.byType(KIconButton)).onPressed,
          isNull,
        );
        await tester.tap(find.byType(KIconButton));
        await tester.pump();
        expect(writer.written, isEmpty);
        expect(favorites.calls, isEmpty);

        plugins.addError(StateError('plugin db failed'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<KIconButton>(find.byType(KIconButton)).onPressed,
          isNull,
        );
        await tester.tap(find.byType(KIconButton));
        await tester.pump();
        expect(writer.written, isEmpty);
        expect(favorites.calls, isEmpty);
      },
    );
  });

  group('OnlineRigFavorites self-check rig helper', () {
    testWidgets(
      'heart presses flow through favoritesControllerProvider and unfavorite dialog',
      (tester) async {
        final rig = OnlineRigFavorites();
        addTearDown(rig.close);
        final handle = tester.ensureSemantics();
        try {
          await _pumpButton(
            tester,
            installId: sourceId,
            overrides: [
              installedPluginProvider(sourceId)
                  .overrideWithValue(AsyncData(audius())),
              onlineCapabilitiesProvider(sourceId).overrideWithValue(null),
              ...rig.overrides,
            ],
          );
          expect(_heartOff, findsOneWidget);

          await tester.tap(find.byType(KIconButton));
          await tester.pumpAndSettle();
          expect(rig.calls, [(id: _card.id, favorite: true)]);
          expect(rig.has(_card.id), isTrue);
          expect(rig.inLibrary(_card.id), isTrue);
          expect(_heartOn, findsOneWidget);

          await tester.tap(find.byType(KIconButton));
          await tester.pumpAndSettle();
          expect(find.text(_en.libraryUnfavoriteTitleOne), findsOneWidget);

          await tester.tap(find.text(_en.libraryFavoriteRemove));
          await tester.pumpAndSettle();
          expect(rig.calls.last, (id: _card.id, favorite: false));
          expect(rig.has(_card.id), isFalse);
          expect(_heartOff, findsOneWidget);
        } finally {
          handle.dispose();
        }
      },
    );
  });
}
