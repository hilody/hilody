import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/online/ui/cloud/accounts/unsupported_accounts.dart';
import 'package:hilody/src/online/ui/cloud/cloud_routes.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_cloud_connections.dart';

/// What the repository tells; holds or fails a removal on demand.
class _Sync implements AccountSync, AccountEvents {
  Completer<void>? gate;
  bool fail = false;
  int touched = 0;

  @override
  Future<T> exclusive<T>(String uid, Future<T> Function() change) async {
    await gate?.future;
    if (fail) throw StateError('failed write');
    return change();
  }

  @override
  void clearAuthFailed(String uid) {}
  @override
  void requestFull(String uid, {Set<String>? keys}) {}
  @override
  Future<void> select(String kind, String uid) async {}
  @override
  Future<void> touch(String uid) async => touched++;
  @override
  Future<void> prune(Set<String> live) async {}
}

const _auth = '{"auth":{"token":"made-up"}}';
const _delete = 'Xoá tài khoản';

/// Real database streams deliver between frames: pump past them, then settle.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.pumpAndSettle();
}

void main() {
  late AppDatabase db;
  late _Sync sync;
  late MemorySettingsStore settings;
  late GoRouter router;

  setUp(() {
    sync = _Sync();
    settings = MemorySettingsStore();
  });

  /// Adds an account of a source this build does not have, with a liked song.
  Future<int> account(String kind, String name, String root, int added) async {
    final id = await addSource(
      db,
      kind: kind,
      uid: kind,
      name: name,
      root: root,
      now: added,
    );
    await db.customStatement('UPDATE sources SET config_json=? WHERE id=?', [
      _auth,
      id,
    ]);
    await addMount(db, id, root: '/$kind');
    final track = await addTrack(db, id, locator: '$kind.mp3');
    await db.customStatement(
      'INSERT OR IGNORE INTO playlists(uid,name,kind,created_at,updated_at) '
      "VALUES('fav','fav','favorites',1,1)",
    );
    await db.customStatement(
      'INSERT INTO playlist_entries'
      '(uid,playlist_id,track_id,sort_key,added_at,updated_at) '
      "SELECT ?,id,?,'a0',2,2 FROM playlists WHERE uid='fav'",
      ['e-$kind', track],
    );
    return id;
  }

  Future<Object?> column(String kind, String name) async =>
      (await db
              .customSelect(
                'SELECT $name AS v FROM sources WHERE uid=?',
                variables: [Variable(kind)],
              )
              .getSingle())
          .data['v'];

  Future<void> start(
    WidgetTester t, {
    String location = cloudUnsupportedAccountsPath,
    bool two = true,
    String name = 'Chats',
    double width = 420,
    double scale = 1,
    Future<CloudAccountDeleteCounts>? counts,
    Future<void> Function()? seeded,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 1600);
    addTearDown(t.view.reset);
    db = openTestDb();
    addTearDown(db.close);
    await account('telegram', name, '', 2000);
    if (two) await account('discord', 'Server', 'not a url', 1000);
    await seeded?.call();
    router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: '/online',
          builder: (_, _) => const Scaffold(body: Text('home')),
          routes: cloudRoutes(testCloudRegistry),
        ),
      ],
    );
    addTearDown(router.dispose);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        extensionRegistryProvider.overrideWithValue(testCloudRegistry),
        settingsStoreProvider.overrideWithValue(settings),
        cloudAccountRepositoryProvider.overrideWithValue(
          CloudAccountRepository(
            db,
            testCloudConnections((_, _) => throw StateError('opened')),
            sync,
            sync,
          ),
        ),
        if (counts != null)
          cloudDeleteSongCountsProvider.overrideWith((_, _) => counts),
      ],
    );
    addTearDown(container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: buildHilodyTheme(brightness: Brightness.light),
          locale: const Locale('vi'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: Scaffold(body: child),
          ),
        ),
      ),
    );
    await settle(t);
  }

  Finder deleteRow() => find.widgetWithText(SetupRowFrame, _delete);

  Future<void> askDelete(WidgetTester t) async {
    await t.tap(deleteRow());
    await settle(t);
  }

  Finder confirm() => find.descendant(
    of: find.byType(KDestructiveButton),
    matching: find.text(_delete),
  );

  testWidgets('the list and the page show the account and write nothing', (
    t,
  ) async {
    final written = <String>[];
    final watch = settings.changes.listen(written.add);
    addTearDown(watch.cancel);
    Future<Object?> changes() async =>
        (await db.customSelect('SELECT total_changes() AS n').getSingle())
            .data['n'];
    Object? before;
    await start(t, seeded: () async => before = await changes());

    expect(find.text('Tài khoản không hỗ trợ'), findsWidgets);
    expect(find.text('2 tài khoản'), findsOneWidget);
    expect(
      find.text(
        'Bản Hilody này không hỗ trợ các loại tài khoản dưới đây. '
        'Bài của chúng vẫn được giữ.',
      ),
      findsOneWidget,
    );
    expect(find.text('Loại: telegram'), findsOneWidget);
    expect(find.text('Loại: discord'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('Chats')).dy,
      lessThan(t.getTopLeft(find.text('Server')).dy),
    );

    await t.tap(find.text('Chats'));
    await settle(t);
    expect(find.text('Tài khoản không hỗ trợ'), findsWidgets);
    expect(
      find.text(
        'Bản Hilody này không hỗ trợ loại tài khoản này. Bài của nó vẫn được '
        'giữ. Thông tin đăng nhập còn trong máy cho tới khi bạn xoá tài khoản.',
      ),
      findsOneWidget,
    );
    expect(find.text('Loại: telegram'), findsOneWidget);
    expect(deleteRow(), findsOneWidget);
    expect(await changes(), before);
    expect(written, isEmpty);
    expect(sync.touched, 0);
  });

  testWidgets('removing drops the login; the last one closes the list', (
    t,
  ) async {
    await start(t);
    await t.tap(find.text('Chats'));
    await settle(t);
    await askDelete(t);
    expect(
      find.bySemanticsLabel(
        RegExp(
          RegExp.escape(
            'Bài đã ♥ hoặc trong playlist vẫn ở lại, mờ. Lịch sử giữ tên bài.',
          ),
        ),
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('thêm lại')), findsNothing);
    expect(find.textContaining('thêm lại'), findsNothing);
    await t.tap(confirm());
    await settle(t);
    expect(await column('telegram', 'config_json'), isNot(contains('auth')));
    expect(await column('telegram', 'deleted_at'), isNotNull);
    expect(await db.select(db.tracks).get(), hasLength(2));
    expect(find.text('1 tài khoản'), findsOneWidget);
    expect(router.state.uri.path, cloudUnsupportedAccountsPath);

    await t.tap(find.text('Server'));
    await settle(t);
    await askDelete(t);
    await t.tap(confirm());
    await settle(t);
    expect(router.state.uri.path, '/online');
    expect(find.text('home'), findsOneWidget);
  });

  for (final keyring in [true, false]) {
    testWidgets('after removing, a keyring session is told of: $keyring', (
      t,
    ) async {
      await start(
        t,
        two: false,
        location: cloudAccountPath('telegram', 'telegram'),
        seeded: keyring
            ? () => db.customStatement(
                "UPDATE sources SET credential_ref='hilody.cloud.telegram.1'",
              )
            : null,
      );
      await askDelete(t);
      await t.tap(confirm());
      await settle(t);
      expect(
        find.textContaining('Có thể còn một phiên đăng nhập'),
        keyring ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('a removal that takes long shows it and Back keeps it going', (
    t,
  ) async {
    await start(
      t,
      two: false,
      location: cloudAccountPath('telegram', 'telegram'),
    );
    sync.gate = Completer();
    await askDelete(t);
    await t.tap(confirm());
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    final row = find.widgetWithText(SetupRowFrame, 'Đang xoá…');
    expect(t.widget<SetupRowFrame>(row).enabled, isFalse);
    await t.binding.handlePopRoute();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('home'), findsOneWidget);
    sync.gate!.complete();
    await settle(t);
    expect(await column('telegram', 'deleted_at'), isNotNull);
    expect(t.takeException(), isNull);
  });

  testWidgets('Back while the last one is removed: the list closes itself', (
    t,
  ) async {
    await start(t, two: false);
    await t.tap(find.text('Chats'));
    await settle(t);
    sync.gate = Completer();
    await askDelete(t);
    await t.tap(confirm());
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.binding.handlePopRoute();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(router.state.uri.path, cloudUnsupportedAccountsPath);
    sync.gate!.complete();
    await settle(t);
    expect(router.state.uri.path, '/online');
    expect(t.takeException(), isNull);
  });

  testWidgets('a removal that fails says so and can be tried again', (t) async {
    await start(
      t,
      two: false,
      location: cloudAccountPath('telegram', 'telegram'),
    );
    sync.fail = true;
    await askDelete(t);
    await t.tap(confirm());
    await settle(t);
    expect(find.text('Không thực hiện được thao tác'), findsOneWidget);
    expect(t.widget<SetupRowFrame>(deleteRow()).enabled, isTrue);
    expect(await column('telegram', 'deleted_at'), isNull);
    sync.fail = false;
    await askDelete(t);
    expect(confirm(), findsOneWidget);
  });

  testWidgets('two taps before a frame ask one time', (t) async {
    final counts = Completer<CloudAccountDeleteCounts>();
    await start(
      t,
      two: false,
      counts: counts.future,
      location: cloudAccountPath('telegram', 'telegram'),
    );
    await t.tap(deleteRow());
    await t.tap(deleteRow());
    counts.complete((total: 1, leaving: 0));
    await settle(t);
    expect(find.byType(AlertDialog, skipOffstage: false), findsOneWidget);
  });

  for (final width in [360.0, 1300.0]) {
    testWidgets('a very long name is whole at 200 %, width $width', (t) async {
      final name = 'Tài khoản âm nhạc của gia đình ' * 4;
      await start(t, two: false, name: name, width: width, scale: 2);
      void whole() {
        expect(
          t.renderObject<RenderParagraph>(find.text(name)).didExceedMaxLines,
          isFalse,
        );
        expect(t.takeException(), isNull);
      }

      whole();
      await t.tap(find.text(name));
      await settle(t);
      expect(
        find.widgetWithText(SetupRowFrame, _delete, skipOffstage: false),
        findsOneWidget,
      );
      whole();
    });
  }

  test('only an account without a source is listed', () {
    CloudAccountView view(String kind) => (
      uid: kind,
      kind: kind,
      name: kind,
      account: null,
      root: '',
      addedAt: 0,
      lastScanAt: null,
    );
    expect(
      unsupportedAccounts(testCloudRegistry, [
        view('telegram'),
        view('subsonic'),
      ]).map((a) => a.kind),
      ['telegram'],
    );
  });
}
