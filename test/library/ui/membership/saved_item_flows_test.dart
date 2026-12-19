import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart' hide SavedItems;
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/data/membership/saved_item_writes.dart'
    show saveItemWrite;
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/ui/membership/saved_item_flows.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart'
    show OnlineWriteRefused;
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KDestructiveButton, buildHilodyTheme;
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';
import '../../browse/support/library_fixture.dart';
import 'membership_invariant.dart';

Future<BuildContext> _pumpHost(
  WidgetTester tester,
  ProviderContainer container, {
  Locale locale = const Locale('vi'),
  double width = 412,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late BuildContext captured;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: locale,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    ),
  );
  return captured;
}

class _StubSavedItems implements SavedItems {
  UnsaveImpact impact = (leaving: 0, total: 0);
  bool unsaveReturnsNull = false;
  bool undoThrows = false;
  int commitCalls = 0;

  @override
  Future<UnsaveImpact> unsaveImpact(SavedRef ref) async => impact;

  @override
  Future<Unsave?> unsave(SavedRef ref, int now) async {
    if (unsaveReturnsNull) return null;
    return Unsave(
      itemId: 1,
      kind: ref.kind,
      deletedAt: now,
      actionId: 'a1',
      oldAddedAt: const {},
    );
  }

  @override
  Future<void> undoUnsave(Unsave receipt, int now) async {
    if (undoThrows) throw StateError('undo failed');
  }

  @override
  Future<void> commitUnsave(Unsave receipt) async {
    commitCalls++;
  }

  @override
  Future<Set<String>> savedRemoteIds(
    String sourceUid,
    String kind,
    Iterable<String> remoteIds,
  ) async => const {};

  @override
  Stream<bool> watchSaved(SavedRef ref) => Stream.value(false);
}

Future<List<TrackId>> _visibleIds(AppDatabase db) =>
    songIds(db, const SongScope.all(), SortOrder.by(SortCriterion.title), '');

void main() {
  group('saveItemAndSay', () {
    testWidgets('shows save toast variants and failed toast on errors', (
      tester,
    ) async {
      final db = openTestDb();
      addTearDown(db.close);
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);
      final ctx = await _pumpHost(tester, container);

      await saveItemAndSay(
        ctx,
        () async => (added: 8, already: 0, capped: false),
        name: 'After Hours',
      );
      await tester.pumpAndSettle();
      expect(find.text('Đã thêm 8 bài vào thư viện'), findsOneWidget);

      await saveItemAndSay(
        ctx,
        () async => (added: 5, already: 3, capped: false),
        name: 'After Hours',
      );
      await tester.pumpAndSettle();
      expect(find.text('Đã thêm 5 bài (3 bài đã có)'), findsOneWidget);

      await saveItemAndSay(
        ctx,
        () async => (added: 0, already: 8, capped: false),
        name: 'After Hours',
      );
      await tester.pumpAndSettle();
      expect(find.text('Đã thêm vào thư viện'), findsOneWidget);

      await saveItemAndSay(
        ctx,
        () async => (added: 1000, already: 0, capped: true),
        name: 'All Out 2010s',
        paged: true,
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Đã thêm 1.000 bài đầu của “All Out 2010s” vào thư viện (tối đa 1.000 bài mỗi lần).',
        ),
        findsOneWidget,
      );

      for (final err in [
        ArgumentError('empty'),
        const OnlineWriteRefused('changed'),
        StateError('disk'),
      ]) {
        ScaffoldMessenger.of(ctx).removeCurrentSnackBar();
        await tester.pumpAndSettle();
        expect(find.text('Không thêm được bài vào thư viện'), findsNothing);
        final res = await saveItemAndSay(
          ctx,
          () async => throw err,
          name: 'After Hours',
        );
        await tester.pumpAndSettle();
        expect(res, isNull);
        expect(find.text('Không thêm được bài vào thư viện'), findsOneWidget);
      }
    });
  });

  group('unsaveItemAndSay with real database', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int remoteSrc;
    late String sourceUid;
    late TrackId r1;
    late TrackId r2;
    late SavedRef ref;

    setUp(() async {
      db = openTestDb();
      addTearDown(db.close);
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        ],
      );
      addTearDown(container.dispose);
      remoteSrc = await addSource(
        db,
        kind: SourceKind.plugin,
        name: 'Audius',
        root: 'audius',
      );
      sourceUid =
          (await db
                  .customSelect(
                    'SELECT uid FROM sources WHERE id = ?',
                    variables: [Variable.withInt(remoteSrc)],
                  )
                  .getSingle())
              .read<String>('uid');
      r1 = TrackId(
        await addLibraryTrack(
          db,
          source: remoteSrc,
          locator: 'r-1',
          title: 'Blinding Lights',
          artists: ['The Weeknd'],
          album: 'After Hours',
          status: TrackStatus.remote,
        ),
      );
      r2 = TrackId(
        await addLibraryTrack(
          db,
          source: remoteSrc,
          locator: 'r-2',
          title: 'Save Your Tears',
          artists: ['The Weeknd'],
          album: 'After Hours',
          status: TrackStatus.remote,
        ),
      );
      await db.customStatement(
        'UPDATE tracks SET in_library = 0 WHERE id IN (?, ?)',
        [r1.value, r2.value],
      );
      ref = (
        sourceUid: sourceUid,
        kind: SavedItemKind.album,
        remoteId: 'alb-ah',
      );
      await saveItemWrite(
        db,
        sourceId: remoteSrc,
        sourceUid: sourceUid,
        kind: SavedItemKind.album,
        remoteId: 'alb-ah',
        snapshot: const SavedItemSnapshot(
          title: 'After Hours',
          artistLine: 'The Weeknd',
          trackCount: 2,
          capped: false,
        ),
        ids: [r1, r2],
        complete: true,
        capped: false,
        now: 1000,
        createIfMissing: true,
      );
    });

    Future<void> checkInvariants() async {
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);
    }

    testWidgets('n = 0 un-saves without dialog, Undo restores, close commits', (
      tester,
    ) async {
      // Hold both songs via Favorites so leaving count == 0.
      await container.read(favoritesControllerProvider).setFavorite([
        r1,
        r2,
      ], true);
      final ctx = await _pumpHost(tester, container);

      var clock = 2000;
      final ok = await unsaveItemAndSay(
        ctx,
        ref,
        name: 'After Hours',
        now: () => clock += 100,
        container: container,
      );
      await tester.pumpAndSettle();

      expect(ok, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Đã bỏ “After Hours” khỏi thư viện'), findsOneWidget);
      expect(find.text('Hoàn tác'), findsOneWidget);
      expect(await _visibleIds(db), unorderedEquals([r1, r2]));
      expect(
        await container.read(savedItemsProvider).savedRemoteIds(
          sourceUid,
          SavedItemKind.album,
          ['alb-ah'],
        ),
        isEmpty,
      );
      await checkInvariants();

      // Undo restores saved item.
      await tester.tap(find.text('Hoàn tác'));
      await tester.pumpAndSettle();
      expect(
        await container.read(savedItemsProvider).savedRemoteIds(
          sourceUid,
          SavedItemKind.album,
          ['alb-ah'],
        ),
        {'alb-ah'},
      );
      await checkInvariants();

      // Un-save again and let SnackBar close -> commits (hard deletes row).
      await unsaveItemAndSay(
        ctx,
        ref,
        name: 'After Hours',
        now: () => clock += 100,
        container: container,
      );
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(ctx).hideCurrentSnackBar();
      await tester.pumpAndSettle();

      final rows = await db.customSelect('SELECT id FROM saved_items').get();
      expect(rows, isEmpty);
      await checkInvariants();
    });

    testWidgets(
      'n > 0 shows non-destructive dialog; Cancel writes nothing; Confirm removes unheld and Undo restores',
      (tester) async {
        // Hold r1 in Favorites; r2 is unheld -> leaving == 1.
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final ctx = await _pumpHost(tester, container);

        // 1) Cancel writes nothing.
        final cancelFlow = unsaveItemAndSay(
          ctx,
          ref,
          name: 'After Hours',
          now: () => 2000,
          container: container,
        );
        await tester.pumpAndSettle();
        expect(find.text('Bỏ 1 bài khỏi thư viện?'), findsOneWidget);
        expect(
          find.text('1 bài của “After Hours” sẽ không còn trong Thư viện.'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            'Bài đã ♥, trong playlist hoặc thêm riêng vẫn ở lại.',
          ),
          findsOneWidget,
        );
        expect(find.byType(KDestructiveButton), findsNothing);
        await tester.tap(find.text('Huỷ'));
        await tester.pumpAndSettle();
        expect(await cancelFlow, isFalse);
        expect(await _visibleIds(db), unorderedEquals([r1, r2]));
        await checkInvariants();

        // 2) Confirm removes only r2; Undo restores r2 with original added_at = 1000.
        var clock = 3000;
        final confirmFlow = unsaveItemAndSay(
          ctx,
          ref,
          name: 'After Hours',
          now: () => clock += 100,
          container: container,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bỏ 1 bài'));
        await tester.pumpAndSettle();
        expect(await confirmFlow, isTrue);
        expect(find.text('Đã bỏ “After Hours” khỏi thư viện'), findsOneWidget);
        expect(await _visibleIds(db), [r1]);
        await checkInvariants();

        await tester.tap(find.text('Hoàn tác'));
        await tester.pumpAndSettle();
        expect(await _visibleIds(db), unorderedEquals([r1, r2]));
        final r2Row = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(r2.value))).getSingle();
        expect(r2Row.addedAt, 1000);
        await checkInvariants();

        // 3) Confirm again and dismiss SnackBar -> commits tombstone.
        final commitFlow = unsaveItemAndSay(
          ctx,
          ref,
          name: 'After Hours',
          now: () => clock += 100,
          container: container,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bỏ 1 bài'));
        await tester.pumpAndSettle();
        expect(await commitFlow, isTrue);
        ScaffoldMessenger.of(ctx).hideCurrentSnackBar();
        await tester.pumpAndSettle();
        expect(
          await db.customSelect('SELECT id FROM saved_items').get(),
          isEmpty,
        );
        await checkInvariants();
      },
    );

    testWidgets(
      'all songs leaving omits stay note; confirming removes all songs',
      (tester) async {
        // Neither r1 nor r2 has another holder -> leaving == total (2 == 2).
        final ctx = await _pumpHost(tester, container);
        final flow = unsaveItemAndSay(
          ctx,
          ref,
          name: 'After Hours',
          now: () => 2000,
          container: container,
        );
        await tester.pumpAndSettle();
        expect(find.text('Bỏ 2 bài khỏi thư viện?'), findsOneWidget);
        expect(
          find.text('2 bài của “After Hours” sẽ không còn trong Thư viện.'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            'Bài đã ♥, trong playlist hoặc thêm riêng vẫn ở lại.',
          ),
          findsNothing,
        );
        expect(find.byType(KDestructiveButton), findsNothing);
        await tester.tap(find.text('Bỏ 2 bài'));
        await tester.pumpAndSettle();
        expect(await flow, isTrue);
        expect(await _visibleIds(db), isEmpty);
        await checkInvariants();
      },
    );

    testWidgets(
      'un-save dialog fits 320 dp at 200 % text with reachable buttons',
      (tester) async {
        // Favorite r1 so the stay note is rendered (longest dialog layout).
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final ctx = await _pumpHost(
          tester,
          container,
          width: 320,
          textScale: 2.0,
        );
        final flow = unsaveItemAndSay(
          ctx,
          ref,
          name: 'After Hours',
          container: container,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.bySemanticsLabel(
            'Bài đã ♥, trong playlist hoặc thêm riêng vẫn ở lại.',
          ),
          findsOneWidget,
        );
        expect(find.text('Huỷ').hitTestable(), findsOneWidget);
        expect(find.text('Bỏ 1 bài').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Huỷ'));
        await tester.pumpAndSettle();
        expect(await flow, isFalse);
      },
    );
  });

  group('unsaveItemAndSay edge cases', () {
    testWidgets('null receipt shows nothing; undo failure shows toast', (
      tester,
    ) async {
      final stub = _StubSavedItems()..unsaveReturnsNull = true;
      final container = ProviderContainer(
        overrides: [savedItemsProvider.overrideWithValue(stub)],
      );
      addTearDown(container.dispose);
      final ctx = await _pumpHost(tester, container);

      const ref = (
        sourceUid: 'src:1',
        kind: SavedItemKind.album,
        remoteId: 'alb-1',
      );
      final ok = await unsaveItemAndSay(
        ctx,
        ref,
        name: 'After Hours',
        container: container,
      );
      await tester.pumpAndSettle();
      expect(ok, isFalse);
      expect(find.byType(SnackBar), findsNothing);

      // Undo failure shows libraryMenuUndoFailed.
      stub
        ..unsaveReturnsNull = false
        ..undoThrows = true;
      final ok2 = await unsaveItemAndSay(
        ctx,
        ref,
        name: 'After Hours',
        container: container,
      );
      await tester.pumpAndSettle();
      expect(ok2, isTrue);
      await tester.tap(find.text('Hoàn tác'));
      await tester.pumpAndSettle();
      expect(find.text('Không hoàn tác được'), findsOneWidget);
    });
  });
}
