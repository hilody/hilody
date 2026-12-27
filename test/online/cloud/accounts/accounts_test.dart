import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart' show removeSource;
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/data/cloud/cloud_accounts_query.dart';
import 'package:hilody/src/library/data/cloud/enrich_runner.dart';
import 'package:hilody/src/library/data/cloud/listing_runner.dart';
import 'package:hilody/src/library/domain/cloud/network_rules.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/online/state/source/cloud_kind_setting.dart';
import 'package:hilody/src/online/ui/cloud/accounts/account_form_page.dart';
import 'package:hilody/src/online/ui/cloud/accounts/account_form_states.dart';
import 'package:hilody/src/online/ui/cloud/accounts/account_status_band.dart';
import 'package:hilody/src/online/ui/cloud/cloud_routes.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/shell/state/nav_history.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart' show addTrack;
import '../../../library/cloud/fixture.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_cloud_connections.dart';

class _Server extends Fixture {
  SourceErrorKind? failure;
  Object? unexpected;
  Completer<void>? delay;
  Completer<void>? scan;
  Completer<void>? touchGate;
  Completer<void>? touchEntered;
  bool queued = false;

  @override
  Future<void> touch(String uid) async {
    await super.touch(uid);
    if (touchGate != null) {
      if (touchEntered != null && !touchEntered!.isCompleted) {
        touchEntered!.complete();
      }
      await touchGate!.future;
    }
  }

  @override
  Future<T> exclusive<T>(String uid, Future<T> Function() change) async {
    if (scan != null) {
      queued = true;
      await scan!.future;
    }
    return super.exclusive(uid, change);
  }

  Future<void> _slowRequest() =>
      // reuse-ok: test-real-sleep: _Server: the shared Stopwatch measures real elapsed time across both requests
      Future<void>.delayed(const Duration(seconds: 6));

  bool slow = false;
  bool probed = false;
  @override
  Future<Result<ScanProbe, SourceError>> probe(
    String folderKey, {
    required CancelToken cancel,
  }) async {
    probed = true;
    if (slow) await _slowRequest();
    return super.probe(folderKey, cancel: cancel);
  }

  CancelToken? token;
  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(CloudFolderPage(folders: []));
  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) async {
    token = cancel;
    if (slow) await _slowRequest();
    await delay?.future;
    if (unexpected case final err?) throw err;
    if (failure case final e?) return Err(SourceError(e));
    return super.connect(cancel: cancel);
  }
}

void main() {
  late _Server f;
  late GoRouter router;
  late ProviderContainer container;
  setUp(() {
    f = _Server();
    addTearDown(f.db.close);
  });
  Future<void> start(
    WidgetTester t, {
    String kind = 'subsonic',
    String? target = 'add',
    SyncPhase phase = SyncPhase.idle,
    SourceError? error,
    double scale = 1,
    double width = 420,
    bool disableAnimations = false,
    bool realServices = false,
    bool realSync = false,
    bool noServices = false,
    bool metered = false,
    bool mobileData = true,
    bool scaffold = true,
    bool realSongCount = false,
    CloudAccountRepository? repoOverride,
    LocalCopiesUi? localCopies,
    ExtensionRegistry? registry,
    CloudSyncController? sync,
    Stream<int>? songCount,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 1000);
    addTearDown(t.view.reset);
    router = GoRouter(
      initialLocation: '/online',
      routes: [
        GoRoute(
          path: '/online',
          builder: (_, _) => const Scaffold(body: Text('home')),
          routes: cloudRoutes(registry ?? testCloudRegistry),
        ),
      ],
    );
    addTearDown(router.dispose);
    container = ProviderContainer(
      overrides: [
        mobileDataDeviceProvider.overrideWithValue(mobileData),
        localCopiesUiProvider.overrideWithValue(localCopies),
        appDatabaseProvider.overrideWithValue(f.db),
        extensionRegistryProvider.overrideWithValue(
          registry ?? testCloudRegistry,
        ),
        if (sync != null) cloudSyncProvider.overrideWithValue(sync),
        if (realServices || realSync || metered || sync != null)
          cloudServicesOverride(
            limiter: HostLimiter(),
            metered: () => metered,
            decode: (_, _) => throw UnsupportedError('No tags'),
            saveCover: (_) => throw UnsupportedError('No covers'),
          ),
        if (repoOverride != null)
          cloudAccountRepositoryProvider.overrideWithValue(repoOverride)
        else if (!realServices && !noServices)
          cloudAccountRepositoryProvider.overrideWithValue(f.repo),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        if ((!realServices && !realSync) || phase != SyncPhase.idle)
          cloudStatusProvider.overrideWith(
            (ref, uid) => Stream.value(
              CloudSyncStatus(
                phase,
                error: error,
                done: 4,
                pending: 5,
                listed: 8,
              ),
            ),
          ),
        if (!realSongCount)
          cloudSongCountProvider.overrideWith(
            (ref, uid) => songCount ?? Stream.value(0),
          ),
        cloudLibraryFoldersProvider.overrideWith(
          (ref, uid) => Stream.value(const []),
        ),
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
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: disableAnimations,
            ),
            child: scaffold ? Scaffold(body: child) : child!,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    router.push(
      '/online/cloud/$kind/accounts${target == null ? '' : '/${Uri.encodeComponent(target)}'}',
    );
    if (phase == SyncPhase.listing) {
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump();
    } else {
      await t.pumpAndSettle();
    }
  }

  Finder field(int i) => find.byType(EditableText).at(i);
  String value(WidgetTester t, int i) =>
      t.widget<EditableText>(field(i)).controller.text;
  Future<void> enter(WidgetTester t, int i, String text) async {
    await t.ensureVisible(field(i));
    await t.enterText(field(i), text);
    await t.pump();
  }

  Future<void> tap(WidgetTester t, String label, {bool settle = true}) async {
    final item = find.text(label, skipOffstage: false).last;
    await t.ensureVisible(item);
    await t.pump();
    await t.tap(find.text(label).last);
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump();
    }
  }

  Future<void> fill(WidgetTester t) async {
    await enter(t, 0, 'music.example.org');
    await enter(t, 1, 'an');
    await enter(t, 2, 'password');
  }

  for (final width in [390.0, 1280.0]) {
    for (final ended in [false, true]) {
      testWidgets('delete waits for the sign out, ended $ended, width $width', (
        t,
      ) async {
        final uid = await f.add();
        final gate = Completer<void>();
        final repo = _SignOutRepo(f, gate.future, ended);
        await start(
          t,
          kind: 'webdav',
          target: uid,
          width: width,
          registry: _signOutRegistry(),
          repoOverride: repo,
        );
        final name = (await f.repo.accounts.live(uid)).source.name;
        await tap(t, 'Xoá tài khoản');
        final confirm = find.byType(KDestructiveButton);
        await t.tap(confirm);
        await t.pump();
        // Still asking: busy, and neither button nor the scrim does anything.
        expect(t.widget<KDestructiveButton>(confirm).busy, isTrue);
        expect(t.widget<KDestructiveButton>(confirm).onPressed, isNull);
        await t.tap(confirm, warnIfMissed: false);
        await t.tap(find.text('Huỷ'), warnIfMissed: false);
        await t.tapAt(const Offset(5, 5));
        await t.pump(const Duration(milliseconds: 400));
        expect(confirm, findsOneWidget);
        expect(repo.removes, 1);

        gate.complete();
        await t.pumpAndSettle();
        expect(confirm, findsNothing);
        expect(
          find.text(
            ended
                ? 'Đã xoá “$name” và đăng xuất'
                : 'Đã xoá “$name”. Tắt phiên ở Thiết bị.',
          ),
          findsOneWidget,
        );
        expect(router.state.uri.path, '/online');
        expect(t.takeException(), isNull);
      });
    }
  }

  Future<(_SignOutRepo, String)> askDelete(
    WidgetTester t,
    Future<void> server, {
    bool ended = true,
    bool songs = false,
    ProFeature? requiredFeature,
  }) async {
    final uid = await f.add();
    if (songs) {
      final source = (await f.repo.accounts.live(uid)).source;
      await addTrack(f.db, source.id, locator: 'a.mp3');
    }
    final repo = _SignOutRepo(f, server, ended);
    await start(
      t,
      kind: 'webdav',
      target: uid,
      registry: _signOutRegistry(requiredFeature: requiredFeature),
      repoOverride: repo,
      realSongCount: songs,
    );
    await tap(t, 'Xoá tài khoản');
    return (repo, uid);
  }

  testWidgets('a failed removal closes the question and says no sign out', (
    t,
  ) async {
    final gate = Completer<void>();
    final (_, uid) = await askDelete(t, gate.future);
    await t.tap(find.byType(KDestructiveButton));
    await t.pump();
    gate.completeError(StateError('no'));
    await t.pumpAndSettle();
    expect(find.byType(KDestructiveButton), findsNothing);
    expect(find.text('Không thực hiện được thao tác'), findsOneWidget);
    expect(find.textContaining('đăng xuất'), findsNothing);
    expect((await f.repo.accounts.live(uid)).source.deletedAt, isNull);
  });

  testWidgets('Back waits, but a removal that hangs does not keep the app', (
    t,
  ) async {
    final gate = Completer<void>();
    final (repo, _) = await askDelete(t, gate.future, ended: false);
    await t.tap(find.byType(KDestructiveButton));
    await t.pump();
    await t.binding.handlePopRoute();
    await t.pump(const Duration(seconds: 9));
    expect(find.byType(KDestructiveButton), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(find.byType(KDestructiveButton), findsNothing);
    expect(find.textContaining('Đã xoá'), findsNothing);

    gate.complete();
    await t.pumpAndSettle();
    expect(repo.removes, 1);
    expect(find.textContaining('Tắt phiên ở Thiết bị.'), findsOneWidget);
    // Long enough to read it.
    await t.pump(const Duration(seconds: 7));
    expect(find.textContaining('Tắt phiên ở Thiết bị.'), findsOneWidget);
  });

  testWidgets('leaving the page meanwhile still tells how to end the session', (
    t,
  ) async {
    final gate = Completer<void>();
    await askDelete(t, gate.future, ended: false);
    await t.tap(find.byType(KDestructiveButton));
    await t.pump();
    router.go('/online');
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(KDestructiveButton), findsNothing);

    gate.complete();
    await t.pumpAndSettle();
    expect(find.textContaining('Tắt phiên ở Thiết bị.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final locked in [false, true]) {
    testWidgets('the source words the delete question, locked $locked', (
      t,
    ) async {
      await askDelete(
        t,
        Future.value(),
        songs: true,
        requiredFeature: locked ? const ProFeature('third') : null,
      );
      final lead = find.text('Hilody đăng xuất khỏi máy chủ.');
      final songs = find.bySemanticsLabel(RegExp('1 bài rời thư viện'));
      final kept = find.text('App kia không đổi.');
      expect(t.getTopLeft(lead).dy, lessThan(t.getTopLeft(songs).dy));
      expect(t.getTopLeft(songs).dy, lessThan(t.getTopLeft(kept).dy));
      expect(find.textContaining('trên server'), findsNothing);
      // No account can be added while the source is locked.
      expect(
        find.bySemanticsLabel(RegExp('cho tới khi bạn thêm lại')),
        locked ? findsNothing : findsOneWidget,
      );
    });
  }

  test('HTTP warning excludes private addresses and loopback', () {
    for (final host in [
      '192.168.1.1',
      '10.0.0.2',
      '172.30.0.1',
      '100.64.2.1',
      '127.0.0.1',
      'nas.local',
      '[::1]',
      'https://music.example.org',
    ]) {
      expect(warnHttp(parseServer(host)), false, reason: host);
    }
    expect(warnHttp(parseServer('100.128.1.2')), true);
    expect(parseServer('ftp://example.org'), isNull);
  });
  testWidgets(
    'empty list opens add, invalid address stays inline, credentials select new account',
    (t) async {
      await start(t, target: null);
      expect(find.text('Chưa có tài khoản Subsonic.'), findsOneWidget);
      await tap(t, 'Thêm tài khoản');
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await fill(t);
      expect(value(t, 3), 'music.example.org');
      expect(find.textContaining('Kết nối không mã hoá'), findsOneWidget);
      await enter(t, 3, 'Nhà');
      await enter(t, 0, 'bad address');
      await tap(t, 'Kiểm tra và thêm');
      expect(find.textContaining('Địa chỉ chưa đúng'), findsOneWidget);
      expect(f.connects, 0);
      await enter(t, 0, 'nas.local');
      expect(value(t, 3), 'Nhà');
      await tap(t, 'Kiểm tra và thêm');
      expect(f.selected, isNotNull);
      expect(router.state.uri.path, '/online');
      router.push('/online/cloud/subsonic/accounts');
      await t.pumpAndSettle();
      expect(find.text('http://nas.local'), findsOneWidget);
      expect(find.text('Kết nối được'), findsOneWidget);
    },
  );
  for (final kind in ['subsonic', 'webdav']) {
    testWidgets('Back after adding a $kind account skips the form', (t) async {
      await start(t, kind: kind, target: null);
      final history = NavHistory(router);
      addTearDown(history.dispose);
      await tap(t, 'Thêm tài khoản');
      await fill(t);
      await tap(t, 'Kiểm tra và thêm');
      expect(f.selected, isNotNull);
      while (history.canGoBack) {
        history.back();
        await t.pumpAndSettle();
        expect(router.state.uri.path, isNot(endsWith('/add')));
        expect(find.text('Kiểm tra và thêm'), findsNothing);
      }
    });
  }
  for (final (failure, label) in [
    (SourceErrorKind.authFailed, 'Sai tên đăng nhập hoặc mật khẩu'),
    (SourceErrorKind.unreachable, 'Không kết nối được music.example.org'),
    (SourceErrorKind.authUnsupported, 'Server chỉ nhận đăng nhập Digest'),
    (SourceErrorKind.notThisProtocol, 'Đây không phải thư mục WebDAV'),
    (SourceErrorKind.protocol, 'Đây không phải server Subsonic'),
  ]) {
    testWidgets('connection feedback for ${failure.name}', (t) async {
      f.failure = failure;
      await start(
        t,
        kind: failure == SourceErrorKind.protocol ? 'subsonic' : 'webdav',
      );
      await fill(t);
      await tap(t, 'Kiểm tra và thêm');
      expect(find.text(label), findsOneWidget);
      expect(f.selected, isNull);
    });
  }
  testWidgets('missing accounts show a lookup error', (t) async {
    await start(t, target: 'missing');
    expect(find.text('Không tải được mục này.'), findsOneWidget);
    expect(find.textContaining('Không kết nối được'), findsNothing);
  });

  testWidgets('failed deletion keeps the account and reports the error', (
    t,
  ) async {
    final uid = await f.add('subsonic');
    await start(t, target: uid);
    f.scan = Completer();
    await tap(t, 'Xoá tài khoản');
    await t.tap(find.byType(KDestructiveButton));
    await t.pumpAndSettle();
    expect(f.queued, isTrue);
    f.scan!.completeError(StateError('failed write'));
    await t.pumpAndSettle();
    expect(find.text('Không thực hiện được thao tác'), findsOneWidget);
    expect((await f.repo.accounts.live(uid)).source.deletedAt, isNull);
  });

  testWidgets('repository initialization failure unlocks the form', (t) async {
    await start(t, noServices: true);
    await fill(t);
    await tap(t, 'Kiểm tra và thêm', settle: false);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Đang kiểm tra…'), findsNothing);
    expect(find.text('Không thực hiện được thao tác'), findsOneWidget);
    expect(t.widget<TextField>(find.byType(TextField).first).enabled, true);
  });
  test('connect and root probe share ten seconds', () async {
    final uid = await f.add();
    await f.repo.addLibraryFolder(uid, 'Music/Albums');
    f.slow = true;
    final repository = checkingRepository(f.repo, CancelToken());
    await expectLater(
      repository.edit(
        uid,
        address: 'https://host/dav/Music',
        username: 'an',
        password: 'password',
        displayName: 'NAS',
        dropFolderKeys: {},
      ),
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.timeout,
        ),
      ),
    );
    expect(f.probed, isTrue);
  });

  test('cancelling checkingRepository ends a hanging connect immediately without waiting for timeout', () async {
    f.delay = Completer();
    final token = CancelToken();
    final repository = checkingRepository(f.repo, token);
    final pending = repository.add(
      'webdav',
      'https://host/dav',
      'an',
      'secret',
      'NAS',
      cancel: token,
    );
    await pumpEventQueue();
    expect(f.token, same(token));
    token.cancel();
    await expectLater(
      pending.timeout(const Duration(milliseconds: 500)),
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      ),
    );
    expect(token.listenerCount, 0);
    f.delay!.complete();
    await pumpEventQueue();
    expect(await f.repo.accounts.watch().first, isEmpty);
  });

  testWidgets('repository cancellation silently unlocks the form', (t) async {
    f.failure = SourceErrorKind.cancelled;
    await start(t);
    await fill(t);
    await tap(t, 'Kiểm tra và thêm');
    expect(find.byType(FormNotice), findsNothing);
    expect(t.widget<TextField>(find.byType(TextField).first).enabled, true);
  });

  testWidgets('save queued behind a scan outlives the connection deadline', (
    t,
  ) async {
    final uid = await f.add();
    await start(t, target: uid, kind: 'webdav');
    f.scan = Completer();
    await enter(t, 2, 'updated');
    await enter(t, 3, 'Renamed');
    await tap(t, 'Kiểm tra và lưu', settle: false);
    await t.pump();
    expect(f.queued, isTrue);
    await t.pump(const Duration(seconds: 11));
    expect(find.textContaining('Không kết nối được'), findsNothing);
    f.scan!.complete();
    await t.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect((await f.repo.accounts.live(uid)).source.name, 'Renamed');
  });

  testWidgets('address and login use Latin keyboards without suggestions', (
    t,
  ) async {
    await start(t);
    for (final i in [0, 1, 2]) {
      final input = t.widget<EditableText>(field(i));
      expect(
        input.keyboardType,
        i == 0 ? TextInputType.url : TextInputType.visiblePassword,
      );
      expect(input.autocorrect, isFalse);
      expect(input.enableSuggestions, isFalse);
    }
  });

  testWidgets('the keyboard walks from the address to the password', (t) async {
    await start(t);
    await t.showKeyboard(field(0));
    for (var i = 0; i < 2; i++) {
      // The key the field asks the keyboard for.
      await t.testTextInput.receiveAction(
        t.widget<EditableText>(field(i)).textInputAction!,
      );
      await t.pump();
    }
    expect(t.widget<EditableText>(field(2)).focusNode.hasFocus, isTrue);
  });

  for (final cancel in [true, false]) {
    testWidgets(
      'checking locks fields and ignores late success after ${cancel ? 'cancel' : 'timeout'}',
      (t) async {
        f.delay = Completer();
        await start(t, scaffold: false);
        await fill(t);
        await tap(t, 'Kiểm tra và thêm', settle: false);
        expect(find.text('Đang kiểm tra…'), findsOneWidget);
        final label = t.element(find.text('Đang kiểm tra…'));
        final style = t
            .widget<RichText>(
              find.descendant(
                of: find.text('Đang kiểm tra…'),
                matching: find.byType(RichText),
              ),
            )
            .text
            .style!;
        expect(style.fontSize, Theme.of(label).textTheme.bodyMedium!.fontSize);
        expect(style.decoration, isNot(TextDecoration.underline));
        expect(
          t.widget<TextField>(find.byType(TextField).first).enabled,
          false,
        );
        if (cancel) {
          await tap(t, 'Huỷ');
        } else {
          await t.pump(const Duration(seconds: 11));
          await t.pumpAndSettle();
          expect(find.textContaining('Không kết nối được'), findsOneWidget);
        }
        expect(f.token!.isCancelled, true);
        f.delay!.complete();
        await t.pumpAndSettle();
        expect(f.selected, isNull);
        expect(t.widget<TextField>(find.byType(TextField).first).enabled, true);
      },
    );
  }
  testWidgets(
    'login required edit keeps saved password on same origin and blocks cross-origin without password',
    (t) async {
      final uid = await f.add('subsonic');
      await start(t, target: uid, phase: SyncPhase.needsLogin);
      expect(f.touched, uid);
      expect(find.text('Cần đăng nhập lại'), findsOneWidget);
      expect(find.textContaining('Nhập mật khẩu mới.'), findsOneWidget);
      expect(value(t, 2), isEmpty);
      expect(find.text('Quét lại toàn bộ'), findsNothing);
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      f.restored = null;
      final beforeConnects = f.connects;
      for (final target in [
        'https://new.host/dav',
        'https://host:8443/dav',
        'http://host/dav',
      ]) {
        await enter(t, 0, target);
        await tap(t, 'Kiểm tra và lưu');
        expect(
          find.text('Nhập lại mật khẩu khi đổi địa chỉ server'),
          findsOneWidget,
          reason: target,
        );
        expect(f.connects, beforeConnects, reason: target);
        expect(f.restored, isNull, reason: target);
      }
      await enter(t, 0, 'https://host/dav/v2');
      await tap(t, 'Kiểm tra và lưu');
      expect(f.restored, containsPair('mode', 'token'));
      expect(find.text('home'), findsOneWidget);
    },
  );
  testWidgets(
    'different root pushes masked prefill only in route extra and preserves edit',
    (t) async {
      final uid = await f.add();
      await f.repo.addLibraryFolder(uid, 'Albums');
      await start(t, target: uid, kind: 'webdav');
      await enter(t, 0, 'https://host/new');
      await tap(t, 'Kiểm tra và lưu');
      expect(find.textContaining('Đường này là thư mục khác'), findsOneWidget);
      await tap(t, 'Thêm thành tài khoản mới');
      expect(router.state.uri.toString(), '/online/cloud/webdav/accounts/add');
      expect(value(t, 0), 'https://host/new');
      expect(value(t, 1), 'u');
      expect(value(t, 2), 'secret');
      expect(value(t, 3), 'host');
      expect(t.widget<EditableText>(field(2)).obscureText, true);
      await t.tap(find.bySemanticsLabel('Hiện mật khẩu'));
      await t.pump();
      expect(t.widget<EditableText>(field(2)).obscureText, false);
      router.pop();
      await t.pumpAndSettle();
      expect(value(t, 0), 'https://host/new');
      expect(value(t, 2), isEmpty);
      await enter(t, 0, 'https://host/dav');
      expect(find.text('Thêm thành tài khoản mới'), findsNothing);
      expect((await f.repo.accounts.live(uid)).source.root, 'https://host/dav');
    },
  );
  for (final skip in [false, true]) {
    testWidgets(
      'adding WebDAV returns to origin after ${skip ? 'skip' : 'choosing root'}',
      (t) async {
        await start(t, kind: 'webdav');
        await fill(t);
        await tap(t, 'Kiểm tra và thêm');
        expect(f.selected, isNotNull);
        expect(find.text('Chọn thư mục nhạc'), findsOneWidget);
        await tap(t, skip ? 'Bỏ qua' : 'Dùng thư mục này');
        expect(find.text('home'), findsOneWidget);
        expect(f.scans, skip ? 0 : 1);
      },
    );
  }
  for (final (name, width, mobileData) in [
    ('a wide window with mobile data asks', 1280.0, true),
    ('a narrow window without mobile data does not ask', 400.0, false),
  ]) {
    testWidgets('$name before a full rescan', (t) async {
      final uid = await f.add();
      await start(
        t,
        target: uid,
        kind: 'webdav',
        metered: true,
        width: width,
        mobileData: mobileData,
      );
      await f.repo.addLibraryFolder(uid, '');
      await tap(t, 'Quét lại toàn bộ');
      expect(
        find.text('Quét lại toàn bộ bằng dữ liệu di động?'),
        mobileData ? findsOneWidget : findsNothing,
      );
      await t.pumpWidget(const SizedBox());
      container.invalidate(cloudSyncProvider);
      await t.pump();
    });
  }
  for (final action in ['wait', 'back', 'outside']) {
    testWidgets('metered rescan prompt: $action', (t) async {
      final uid = await f.add();
      await start(t, target: uid, kind: 'webdav', metered: true);
      final container = ProviderScope.containerOf(
        t.element(field(0)),
        listen: false,
      );
      final sync = container.read(cloudSyncProvider);
      await sync.trigger(uid);
      expect(sync.status(uid).phase, SyncPhase.noLibraryFolders);
      await f.repo.addLibraryFolder(uid, '');
      await tap(t, 'Quét lại toàn bộ');
      expect(
        find.text('Quét lại toàn bộ bằng dữ liệu di động?'),
        findsOneWidget,
      );
      expect(find.text('Quét ngay'), findsOneWidget);
      if (action == 'wait') {
        await tap(t, 'Chờ Wi-Fi');
        expect(sync.status(uid).phase, SyncPhase.waitingUnmetered);
      } else {
        if (action == 'back') {
          await t.binding.handlePopRoute();
        } else {
          await t.tapAt(const Offset(5, 5));
        }
        await t.pumpAndSettle();
        expect(sync.status(uid).phase, SyncPhase.noLibraryFolders);
      }
      expect(find.text('Quét ngay'), findsNothing);
      expect(find.text('Quét lại toàn bộ'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      container.invalidate(cloudSyncProvider);
      await t.pump();
    });
  }
  bool rowEnabled(WidgetTester t, String label) => t
      .widget<SetupRowFrame>(find.widgetWithText(SetupRowFrame, label))
      .enabled;

  testWidgets('two taps start one rescan, and the row is off until it ends', (
    t,
  ) async {
    final uid = await f.add();
    final sync = _Sync()..hold = Completer();
    await start(t, kind: 'webdav', target: uid, sync: sync);
    final row = find.text('Quét lại toàn bộ');
    await t.ensureVisible(row);
    await t.pump();
    await t.tap(row);
    await t.tap(row);
    await t.pump();
    expect(sync.rescans, 1);
    expect(rowEnabled(t, 'Quét lại toàn bộ'), isFalse);
    sync.hold!.complete();
    await t.pumpAndSettle();
    expect(rowEnabled(t, 'Quét lại toàn bộ'), isTrue);
  });

  testWidgets('two taps on mobile data ask one time', (t) async {
    final uid = await f.add();
    // The count is not there yet when both taps land.
    final count = StreamController<int>.broadcast();
    addTearDown(count.close);
    await start(
      t,
      kind: 'webdav',
      target: uid,
      sync: _Sync(),
      metered: true,
      songCount: count.stream,
    );
    final row = find.text('Quét lại toàn bộ');
    await t.ensureVisible(row);
    await t.pump();
    await t.tap(row);
    await t.tap(row);
    await t.pump();
    count.add(3);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog, skipOffstage: false), findsOneWidget);
  });

  testWidgets('a rescan that fails says so and logs only the type', (t) async {
    final logs = <LogRecord>[];
    final sub = Logger('cloud.sync_action').onRecord.listen(logs.add);
    addTearDown(sub.cancel);
    final uid = await f.add();
    final sync = _Sync()..error = StateError('private detail');
    await start(t, kind: 'webdav', target: uid, sync: sync);
    await tap(t, 'Quét lại toàn bộ');
    expect(find.text('Không thực hiện được thao tác'), findsOneWidget);
    expect(rowEnabled(t, 'Quét lại toàn bộ'), isTrue);
    expect(t.takeException(), isNull);
    expect(logs.single.message, contains('StateError'));
    expect(logs.single.message, isNot(contains('private detail')));
  });

  /// A scanning source that needs Pro, on an account with a library folder.
  Future<String> lockedAccount() async {
    final uid = await f.add();
    await f.repo.addLibraryFolder(uid, '');
    await f.db.customStatement("UPDATE sources SET kind='fake-cloud'");
    return uid;
  }

  for (final (label, phase) in [
    ('Quét lại toàn bộ', SyncPhase.idle),
    ('Tiếp tục', SyncPhase.enrichPaused),
  ]) {
    testWidgets('$label on a locked source says it needs Pro', (t) async {
      final uid = await lockedAccount();
      await start(
        t,
        kind: 'fake-cloud',
        target: uid,
        phase: phase,
        realSync: true,
        registry: thirdCloudRegistry(
          scans: true,
          requiredFeature: const ProFeature('cloud'),
        ),
      );
      final sync = container.read(cloudSyncProvider);
      final before = sync.status(uid);
      await tap(t, label);
      expect(find.text('Tài khoản “Cloud” cần Hilody Pro.'), findsOneWidget);
      expect(sync.status(uid), same(before));
      await t.pumpWidget(const SizedBox());
      container.invalidate(cloudSyncProvider);
      await t.pump();
    });
  }

  for (final locked in [true, false]) {
    testWidgets('a failed account, locked $locked, offers a retry', (t) async {
      final uid = await lockedAccount();
      await start(
        t,
        kind: 'fake-cloud',
        target: uid,
        phase: SyncPhase.failed,
        registry: thirdCloudRegistry(
          scans: true,
          requiredFeature: locked ? const ProFeature('cloud') : null,
        ),
      );
      expect(find.byType(KInlineNotice), findsOneWidget);
      expect(find.text('Thử lại'), locked ? findsNothing : findsOneWidget);
    });
  }

  testWidgets('a closed keyring offers a retry and a new sign-in', (t) async {
    final uid = await lockedAccount();
    await start(
      t,
      kind: 'fake-cloud',
      target: uid,
      phase: SyncPhase.failed,
      error: const SourceError(
        SourceErrorKind.unreachable,
        loginStoreUnavailable: true,
      ),
      registry: thirdCloudRegistry(scans: true),
    );
    // The library section below says it too, when the list has built it.
    expect(
      find.descendant(
        of: find.byType(KInlineNotice),
        matching: find.text('Không mở được kho khoá của máy'),
      ),
      findsOneWidget,
    );
    expect(find.text('Thử lại'), findsOneWidget);

    await tap(t, 'Đăng nhập lại');

    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/online/cloud/fake-cloud/accounts/add',
    );
  });

  testWidgets('a nested root keeps contained folders without asking', (
    t,
  ) async {
    final uid = await f.add();
    await f.repo.addLibraryFolder(uid, 'Music/Albums');
    await start(t, target: uid, kind: 'webdav');
    await enter(t, 0, 'https://host/dav/Music');
    await tap(t, 'Kiểm tra và lưu');
    expect(find.text('home'), findsOneWidget);
    final account = await f.repo.accounts.live(uid);
    final folders = await liveRemoteLibraryFolders(f.db, account.source.id);
    expect(folders.single.folderKey, 'Albums');
  });
  testWidgets('outside folders require drop confirmation before save', (
    t,
  ) async {
    final uid = await f.add();
    await f.repo.addLibraryFolder(uid, 'Other/Albums');
    await start(t, target: uid, kind: 'webdav');
    await enter(t, 0, 'https://host/dav/FLAC');
    await tap(t, 'Kiểm tra và lưu');
    expect(find.textContaining('không chứa “Albums”'), findsOneWidget);
    expect(find.text('Bỏ 1 thư mục khỏi Thư viện?'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp(RegExp.escape('Lịch sử giữ tên bài. Bài đã ♥')),
      ),
      findsOneWidget,
    );
    await tap(t, 'Huỷ');
    expect(f.stops, 1);
    await tap(t, 'Kiểm tra và lưu');
    await tap(t, 'Bỏ và lưu');
    expect(
      (await f.repo.accounts.live(uid)).source.root,
      'https://host/dav/FLAC',
    );
  });
  testWidgets(
    'restoring an invalid Subsonic credential reports login failure to sync',
    (t) async {
      final uid = await f.add('subsonic');
      await start(t, target: uid, realServices: true);
      final container = ProviderScope.containerOf(
        t.element(field(0)),
        listen: false,
      );
      final sync = container.read(cloudSyncProvider);
      sync.reportError(uid, const SourceError(SourceErrorKind.unreachable));
      await t.pumpAndSettle();
      await tap(t, 'Thử lại');
      expect(sync.status(uid).phase, SyncPhase.needsLogin);
      expect(find.text('Cần đăng nhập lại'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      container.invalidate(cloudSyncProvider);
      await t.pump();
    },
  );
  testWidgets(
    'WebDAV delete counts scanned songs only in this library account',
    (t) async {
      final uid = await f.add();
      f.probes['Music'] = const ScanProbe(caps: caps);
      f.files['Music'] = const [
        RemoteEntry(locator: 'Music/a.mp3', name: 'a'),
        RemoteEntry(locator: 'Music/b.mp3', name: 'b'),
      ];
      await f.repo.addLibraryFolder(uid, 'Music');
      await ListingRunner(f.db, f).run(uid, CancelToken());
      final other = await f.add('webdav', 'https://other');
      await addTrack(
        f.db,
        (await f.repo.accounts.live(other)).source.id,
        locator: 'other.mp3',
      );
      await start(t, kind: 'webdav', target: uid, realSongCount: true);
      await tap(t, 'Xoá tài khoản');
      expect(find.textContaining('2 bài rời thư viện'), findsOneWidget);
    },
  );

  testWidgets('delete dialog of a third source that does not scan', (t) async {
    final uid = await f.add('subsonic');
    final source = (await f.repo.accounts.live(uid)).source;
    await addTrack(f.db, source.id, locator: 'a', status: 'remote');
    await f.db.customStatement('UPDATE tracks SET in_library=1');
    await f.db.customStatement("UPDATE sources SET kind='fake-cloud'");
    await start(
      t,
      kind: 'fake-cloud',
      target: uid,
      registry: thirdCloudRegistry(scans: false),
      realSongCount: true,
    );
    await tap(t, 'Xoá tài khoản');
    expect(
      find.textContaining('1 bài đã thêm vào Thư viện sẽ rời thư viện'),
      findsOneWidget,
    );
  });

  testWidgets('delete dialog carries the line about the local copies', (
    t,
  ) async {
    final uid = await f.add('subsonic');
    await start(
      t,
      target: uid,
      localCopies: LocalCopiesUi(
        removalNote: (context, sourceUid) => Text('copies of $sourceUid'),
      ),
    );
    await tap(t, 'Xoá tài khoản');
    expect(find.text('copies of $uid'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('copies of $uid')).dy,
      lessThan(t.getTopLeft(find.textContaining('trên server')).dy),
    );
  });

  testWidgets('delete confirms retained songs and re-add omits password', (
    t,
  ) async {
    final uid = await f.add('subsonic');
    final source = (await f.repo.accounts.live(uid)).source;
    for (var i = 0; i < 48; i++) {
      await addTrack(f.db, source.id, locator: 'song-$i', status: 'remote');
    }
    await addTrack(f.db, source.id, locator: 'hidden', status: 'hidden');
    await f.db.customStatement(
      'UPDATE tracks SET in_library=1 WHERE source_id=?',
      [source.id],
    );
    await addTrack(f.db, source.id, locator: 'unsaved', status: 'remote');
    await start(t, target: uid, realSongCount: true);
    await tap(t, 'Xoá tài khoản');
    expect(find.textContaining('48 bài đã thêm'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp(RegExp.escape('Bài đã ♥ hoặc trong playlist vẫn ở lại, mờ')),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('cho tới khi bạn thêm lại tài khoản này')),
      findsOneWidget,
    );
    await t.tap(
      find.descendant(
        of: find.byType(KDestructiveButton),
        matching: find.text('Xoá tài khoản'),
      ),
    );
    await t.pumpAndSettle();
    expect((await f.repo.accounts.find(uid))!.source.deletedAt, isNotNull);
    expect(router.state.uri.path, '/online');
    await openCloudAccountReAdd(t.element(find.text('home')), uid);
    await t.pumpAndSettle();
    expect(value(t, 0), 'https://host/dav');
    expect(value(t, 1), 'u');
    expect(value(t, 2), isEmpty);
  });
  for (final width in [390.0, 1280.0]) {
    testWidgets('long Vietnamese account name at 200 percent width $width', (
      t,
    ) async {
      final name = 'Tài khoản âm nhạc của gia đình ' * 4;
      await f.repo.add('subsonic', 'https://host.example', 'u', 'pass', name);
      await start(t, target: null, width: width, scale: 2);
      expect(find.text(name), findsOneWidget);
      await tap(t, name);
      expect(value(t, 3), name);
      expect(t.takeException(), isNull);
    });
  }

  for (final editing in [true, false]) {
    testWidgets(
      'duplicate ${editing ? 'edit' : 'add'} redirects to existing account',
      (t) async {
        final original = await f.add('subsonic');
        final target = editing
            ? await f.add('subsonic', 'https://host/other')
            : 'add';
        await start(t, target: target);
        await enter(t, 0, 'https://host/dav');
        if (!editing) {
          await enter(t, 1, 'u');
          await enter(t, 2, 'pass');
        }
        await tap(t, editing ? 'Kiểm tra và lưu' : 'Kiểm tra và thêm');
        expect(router.state.pathParameters['uid'], original);
        expect(find.textContaining('Tài khoản này đã có'), findsOneWidget);
        expect(value(t, 2), isEmpty);
      },
    );
  }
  for (final (phase, text) in [
    (SyncPhase.listing, 'Đang liệt kê · 8 bài'),
    (SyncPhase.enriching, 'Đang đọc tag · 4 / 9'),
    (SyncPhase.enrichPaused, 'Đã dừng đọc tag · 4 / 9'),
    (SyncPhase.waitingUnmetered, 'Chờ Wi-Fi để đọc tag (5 bài)'),
    (SyncPhase.rateLimited, 'Server bận, thử lại sau'),
    (SyncPhase.failed, 'Không kết nối được'),
  ]) {
    testWidgets('WebDAV band ${phase.name}', (t) async {
      final uid = await f.add();
      await start(t, target: uid, kind: 'webdav', phase: phase);
      expect(
        find.descendant(
          of: find.byType(AccountStatusBand),
          matching: find.text(text),
        ),
        findsOneWidget,
      );
      if (phase == SyncPhase.enriching) {
        expect(find.text('Dừng'), findsOneWidget);
      }
      if (phase == SyncPhase.enrichPaused) {
        expect(find.text('Tiếp tục'), findsOneWidget);
      }
      if (phase == SyncPhase.failed) {
        expect(find.text('Thử lại'), findsOneWidget);
      }
      await t.ensureVisible(find.text('Quét lại toàn bộ', skipOffstage: false));
      await t.pump();
      expect(find.text('Quét lại toàn bộ'), findsOneWidget);
    });
  }

  testWidgets(
    'adding a Subsonic account from the list selects it via real prefs and opens the Subsonic cloud page',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(420, 1000);
      addTearDown(t.view.reset);

      final settings = MemorySettingsStore();
      router = GoRouter(
        initialLocation: '/online',
        routes: [
          GoRoute(
            path: '/online',
            builder: (_, _) => const Scaffold(body: Text('home')),
            routes: cloudRoutes(testCloudRegistry),
          ),
        ],
      );
      addTearDown(router.dispose);
      container = ProviderContainer(
        overrides: [
          extensionRegistryProvider.overrideWithValue(testCloudRegistry),
          appDatabaseProvider.overrideWithValue(f.db),
          settingsStoreProvider.overrideWithValue(settings),
          cloudAccountRepositoryProvider.overrideWith(
            (ref) => CloudAccountRepository(
              f.db,
              testCloudConnections((kind, request) {
                f.auth = const {'mode': 'token', 't': 'tok', 's': 'salt'};
                return f;
              }),
              f,
              ref.watch(cloudAccountPrefsProvider.notifier),
            ),
          ),
          cloudStatusProvider.overrideWith(
            (ref, uid) => Stream.value(const CloudSyncStatus(SyncPhase.idle)),
          ),
          cloudSongCountProvider.overrideWith((ref, uid) => Stream.value(0)),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(cloudAccountRepositoryProvider);
      final firstResult = await repo.add(
        'subsonic',
        'https://first.example',
        'u',
        'secret',
        'Navidrome Home',
      );
      final firstUid = (firstResult as Added).uid;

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
            builder: (_, child) => Scaffold(body: child),
          ),
        ),
      );
      await t.pumpAndSettle();
      final accountsSub = container.listen(cloudAccountsProvider, (_, _) {});
      addTearDown(accountsSub.close);
      await container.read(cloudAccountsProvider.future);
      expect(
        container.read(viewedCloudAccountUidProvider('subsonic')),
        firstUid,
      );
      expect(container.read(cloudKindSettingProvider), isNull);

      router.push('/online/cloud/subsonic/accounts');
      await t.pumpAndSettle();
      await t.tap(byIconButton('Thêm tài khoản'));
      await t.pumpAndSettle();
      await enter(t, 0, 'https://second.example');
      await enter(t, 1, 'alice');
      await enter(t, 2, 'secret');
      await tap(t, 'Kiểm tra và thêm');

      final accounts = await container.read(cloudAccountsProvider.future);
      final second = accounts.firstWhere(
        (a) => a.uid != firstUid && a.kind == 'subsonic',
      );
      expect(router.state.uri.path, '/online');
      expect(find.text('home'), findsOneWidget);
      expect(container.read(cloudKindSettingProvider), 'subsonic');
      expect(
        container.read(viewedCloudAccountUidProvider('subsonic')),
        second.uid,
      );
      expect(
        container.read(cloudAccountPrefsProvider).view['subsonic'],
        second.uid,
      );
    },
  );

  testWidgets(
    'adding a Subsonic account from first-run pops back to setupPath',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(420, 1000);
      addTearDown(t.view.reset);

      final settings = MemorySettingsStore();
      router = GoRouter(
        initialLocation: '/first-run',
        routes: [
          GoRoute(
            path: '/first-run',
            builder: (_, state) => state.extra is Widget
                ? Scaffold(body: state.extra! as Widget)
                : const Scaffold(body: Text('first-run-root')),
          ),
          GoRoute(
            path: '/online',
            builder: (_, _) => const Scaffold(body: Text('home')),
          ),
        ],
      );
      addTearDown(router.dispose);
      container = ProviderContainer(
        overrides: [
          extensionRegistryProvider.overrideWithValue(testCloudRegistry),
          appDatabaseProvider.overrideWithValue(f.db),
          settingsStoreProvider.overrideWithValue(settings),
          cloudAccountRepositoryProvider.overrideWith(
            (ref) => CloudAccountRepository(
              f.db,
              testCloudConnections((kind, request) {
                f.auth = const {'mode': 'token', 't': 'tok', 's': 'salt'};
                return f;
              }),
              f,
              ref.watch(cloudAccountPrefsProvider.notifier),
            ),
          ),
          cloudStatusProvider.overrideWith(
            (ref, uid) => Stream.value(const CloudSyncStatus(SyncPhase.idle)),
          ),
          cloudSongCountProvider.overrideWith((ref, uid) => Stream.value(0)),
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
            builder: (context, child) => Scaffold(body: child),
          ),
        ),
      );
      await t.pumpAndSettle();
      router.push(
        '/first-run',
        extra: CloudAccountFormPage(
          kind: subsonicKind,
          setupPath: '/first-run',
        ),
      );
      await t.pumpAndSettle();

      await enter(t, 0, 'https://first.example');
      await enter(t, 1, 'alice');
      await enter(t, 2, 'secret');
      await tap(t, 'Kiểm tra và thêm');

      expect(router.state.uri.path, '/first-run');
      expect(find.text('first-run-root'), findsOneWidget);
      expect(container.read(cloudKindSettingProvider), isNull);
    },
  );

  testWidgets(
    'cancelling a queued edit aborts the database commit and folder rebase',
    (t) async {
      final uid = await f.add();
      final source = (await f.repo.accounts.live(uid)).source;
      await f.repo.addLibraryFolder(uid, 'Music/Albums');
      await start(t, target: uid, kind: 'webdav');
      f.scan = Completer();
      await enter(t, 0, 'https://host/dav/Music');
      await enter(t, 3, 'ShouldNotPersist');
      await tap(t, 'Kiểm tra và lưu', settle: false);
      await t.pump();
      expect(f.queued, isTrue);

      await tap(t, 'Huỷ', settle: false);
      await t.pump();
      expect(find.text('Đang kiểm tra…'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField).first).enabled,
        isFalse,
      );
      expect(
        t.getSemantics(find.widgetWithText(TextButton, 'Huỷ')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );

      f.scan!.complete();
      await t.pumpAndSettle();
      expect(find.text('home'), findsNothing);
      expect(find.textContaining('Đã lưu'), findsNothing);
      expect(t.widget<TextField>(find.byType(TextField).first).enabled, isTrue);
      final after = await f.repo.accounts.live(uid);
      expect(after.source.root, 'https://host/dav');
      expect(after.source.name, 'Cloud');
      expect(
        (await liveRemoteLibraryFolders(f.db, source.id)).single.folderKey,
        'Music/Albums',
      );
    },
  );

  for (final changeUsername in [true, false]) {
    testWidgets(
      'auth failure on proposed ${changeUsername ? 'username' : 'path'} with blank password does not block original account',
      (t) async {
        final uid = await f.add('webdav');
        await start(t, target: uid, kind: 'webdav', realSync: true);
        final sync = container.read(cloudSyncProvider);
        expect(sync.status(uid).phase, SyncPhase.idle);

        f.failure = SourceErrorKind.authFailed;
        if (changeUsername) {
          await enter(t, 1, 'another-user');
        } else {
          await enter(t, 0, 'https://host/other');
        }
        await tap(t, 'Kiểm tra và lưu');

        expect(find.text('Sai tên đăng nhập hoặc mật khẩu'), findsOneWidget);
        expect(sync.status(uid).phase, SyncPhase.idle);
        expect(find.text('Cần đăng nhập lại'), findsNothing);

        await t.pumpWidget(const SizedBox());
        container.invalidate(cloudSyncProvider);
        await t.pump();
      },
    );
  }

  for (final cancelDuringLookup in [false, true]) {
    testWidgets(
      'duplicate lookup retains form ownership (${cancelDuringLookup ? 'cancelled' : 'completed'})',
      (t) async {
        final original = await f.add('subsonic');
        final gate = Completer<void>();
        final entered = Completer<void>();
        final slowRepo = _SlowDuplicateRepo(f, gate.future, entered);
        await start(t, target: 'add', repoOverride: slowRepo);
        await enter(t, 0, 'https://host/dav');
        await enter(t, 1, 'u');
        await enter(t, 2, 'pass');
        await tap(t, 'Kiểm tra và thêm', settle: false);
        await entered.future;
        await t.pump();

        expect(find.text('Đang kiểm tra…'), findsOneWidget);
        expect(find.text('Kiểm tra và thêm'), findsNothing);
        expect(
          t.widget<TextField>(find.byType(TextField).first).enabled,
          isFalse,
        );

        if (cancelDuringLookup) {
          await tap(t, 'Huỷ', settle: false);
          await t.pump();
          gate.complete();
          await t.pumpAndSettle();
          expect(router.state.pathParameters['uid'], isNull);
          expect(find.textContaining('Tài khoản này đã có'), findsNothing);
          expect(
            t.widget<TextField>(find.byType(TextField).first).enabled,
            isTrue,
          );
        } else {
          gate.complete();
          await t.pumpAndSettle();
          expect(router.state.pathParameters['uid'], original);
          expect(find.textContaining('Tài khoản này đã có'), findsOneWidget);
        }
      },
    );
  }

  testWidgets(
    'unexpected submit failure logs safe operation and type without secrets',
    (t) async {
      final logs = <LogRecord>[];
      final sub = Logger('cloud.account_form').onRecord.listen(logs.add);
      addTearDown(sub.cancel);
      f.unexpected = StateError('https://secret.example/dav u:hunter2');
      await start(t, target: 'add');
      await fill(t);
      await tap(t, 'Kiểm tra và thêm');

      expect(find.text('Không thực hiện được thao tác'), findsOneWidget);
      final warnings = logs.where((r) => r.level >= Level.WARNING).toList();
      expect(warnings, hasLength(1));
      expect(warnings.single.message, contains('add'));
      expect(warnings.single.message, contains('StateError'));
      expect(warnings.single.message, isNot(contains('secret.example')));
      expect(warnings.single.message, isNot(contains('hunter2')));
      expect(warnings.single.error, isNull);
    },
  );

  for (final target in [
    'https://evil.example/new',
    'https://host:8443/new',
    'http://host/new',
  ]) {
    testWidgets(
      'prefilled add invalidates stored password on origin change ($target) and requires re-entry',
      (t) async {
        final uid = await f.add();
        await f.repo.addLibraryFolder(uid, 'Albums');
        await start(t, target: uid, kind: 'webdav');
        await enter(t, 0, 'https://host/new');
        await tap(t, 'Kiểm tra và lưu');
        await tap(t, 'Thêm thành tài khoản mới');
        expect(value(t, 2), 'secret');

        final beforeConnects = f.connects;
        await enter(t, 0, target);
        expect(value(t, 2), isEmpty);
        expect(
          find.text('Nhập lại mật khẩu khi đổi địa chỉ server'),
          findsOneWidget,
        );
        expect(
          t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull,
        );
        await tap(t, 'Kiểm tra và thêm');
        expect(f.connects, beforeConnects);

        await enter(t, 2, 'fresh-secret');
        await t.pumpAndSettle();
        expect(
          find.text('Nhập lại mật khẩu khi đổi địa chỉ server'),
          findsNothing,
        );
        await tap(t, 'Kiểm tra và thêm');
        expect(f.connects, beforeConnects + 1);
        expect(f.auth['password'], 'fresh-secret');
        expect(find.text('Chọn thư mục nhạc'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'prefilled add still clears password on origin change after edit and Backspace',
    (t) async {
      final uid = await f.add();
      await f.repo.addLibraryFolder(uid, 'Albums');
      await start(t, target: uid, kind: 'webdav');
      await enter(t, 0, 'https://host/new');
      await tap(t, 'Kiểm tra và lưu');
      await tap(t, 'Thêm thành tài khoản mới');
      expect(value(t, 2), 'secret');

      final initial = value(t, 2);
      await enter(t, 2, '${initial}x');
      await enter(t, 2, value(t, 2).substring(0, value(t, 2).length - 1));
      expect(value(t, 2), 'secret');

      final beforeConnects = f.connects;
      await enter(t, 0, 'http://other.example/new');
      expect(value(t, 2), isEmpty);
      expect(
        find.text('Nhập lại mật khẩu khi đổi địa chỉ server'),
        findsOneWidget,
      );
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tap(t, 'Kiểm tra và thêm');
      expect(f.connects, beforeConnects);

      await enter(t, 2, 'secret');
      await tap(t, 'Kiểm tra và thêm');
      expect(f.connects, beforeConnects);
      expect(value(t, 2), isEmpty);
      expect(
        find.text('Nhập lại mật khẩu khi đổi địa chỉ server'),
        findsOneWidget,
      );

      await enter(t, 2, 'fresh-secret');
      await t.pumpAndSettle();
      expect(
        find.text('Nhập lại mật khẩu khi đổi địa chỉ server'),
        findsNothing,
      );
      await tap(t, 'Kiểm tra và thêm');
      expect(f.connects, beforeConnects + 1);
      expect(f.auth['password'], 'fresh-secret');
      expect(find.text('Chọn thư mục nhạc'), findsOneWidget);
    },
  );

  testWidgets(
    'prefilled add clears partially edited password on leaving original origin',
    (t) async {
      final uid = await f.add();
      await f.repo.addLibraryFolder(uid, 'Albums');
      await start(t, target: uid, kind: 'webdav');
      await enter(t, 0, 'https://host/new');
      await tap(t, 'Kiểm tra và lưu');
      await tap(t, 'Thêm thành tài khoản mới');
      expect(value(t, 2), 'secret');

      await enter(t, 2, '${value(t, 2)}x');
      final beforeConnects = f.connects;
      await enter(t, 0, 'http://other.example/new');
      expect(value(t, 2), isEmpty);
      expect(
        find.text('Nhập lại mật khẩu khi đổi địa chỉ server'),
        findsOneWidget,
      );
      await tap(t, 'Kiểm tra và thêm');
      expect(f.connects, beforeConnects);
    },
  );

  testWidgets(
    'prefilled add preserves masked password across a same-origin path change',
    (t) async {
      final uid = await f.add();
      await f.repo.addLibraryFolder(uid, 'Albums');
      await start(t, target: uid, kind: 'webdav');
      await enter(t, 0, 'https://host/new');
      await tap(t, 'Kiểm tra và lưu');
      await tap(t, 'Thêm thành tài khoản mới');
      expect(value(t, 2), 'secret');

      final beforeConnects = f.connects;
      await enter(t, 0, 'https://host/another');
      expect(value(t, 2), 'secret');
      expect(t.widget<EditableText>(field(2)).obscureText, isTrue);
      expect(
        find.text('Nhập lại mật khẩu khi đổi địa chỉ server'),
        findsNothing,
      );
      await tap(t, 'Kiểm tra và thêm');
      expect(f.connects, beforeConnects + 1);
      expect(f.auth['password'], 'secret');
      expect(find.text('Chọn thư mục nhạc'), findsOneWidget);
    },
  );

  for (final headerBack in [false, true]) {
    testWidgets(
      '${headerBack ? 'header' : 'system'} Back during queued edit cancels before commit without double pop',
      (t) async {
        final uid = await f.add();
        await start(t, target: uid, kind: 'webdav');
        f.scan = Completer();
        await enter(t, 2, 'updated');
        await enter(t, 3, 'Renamed');
        await tap(t, 'Kiểm tra và lưu', settle: false);
        await t.pump();
        expect(f.queued, isTrue);

        if (headerBack) {
          await t.tap(byIconButton('Quay lại'));
        } else {
          await t.binding.handlePopRoute();
        }
        await t.pump();
        f.scan!.complete();
        await t.pumpAndSettle();

        expect(t.takeException(), isNull);
        expect(find.text('home'), findsOneWidget);
        expect(find.textContaining('Đã lưu'), findsNothing);
        expect((await f.repo.accounts.live(uid)).source.name, 'Cloud');
      },
    );
  }

  testWidgets(
    'system Back and header Back are blocked during irrevocable commit',
    (t) async {
      final uid = await f.add();
      await start(t, target: uid, kind: 'webdav');
      f.touchEntered = Completer();
      f.touchGate = Completer();
      await enter(t, 3, 'Committed');
      await tap(t, 'Kiểm tra và lưu', settle: false);
      await f.touchEntered!.future;
      await t.pump();

      await t.binding.handlePopRoute();
      await t.pump();
      expect(find.text('Chỉnh sửa tài khoản'), findsOneWidget);
      expect(find.text('home'), findsNothing);

      await t.tap(byIconButton('Quay lại'));
      await t.pump();
      expect(find.text('Chỉnh sửa tài khoản'), findsOneWidget);
      expect(find.text('home'), findsNothing);

      f.touchGate!.complete();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('home'), findsOneWidget);
      expect(find.text('Đã lưu “Committed”'), findsOneWidget);
    },
  );

  testWidgets(
    'late edit completion on a non-current route does not pop the covering route',
    (t) async {
      final uid = await f.add();
      await start(t, target: uid, kind: 'webdav');
      f.touchEntered = Completer();
      f.touchGate = Completer();
      await enter(t, 3, 'Committed');
      await tap(t, 'Kiểm tra và lưu', settle: false);
      await f.touchEntered!.future;
      await t.pump();

      router.push('/online/cloud/webdav/accounts');
      await t.pumpAndSettle();
      expect(router.state.uri.path, '/online/cloud/webdav/accounts');

      f.touchGate!.complete();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(router.state.uri.path, '/online/cloud/webdav/accounts');
    },
  );

  testWidgets('checking indicator honours reduced motion', (t) async {
    f.delay = Completer();
    await start(t, disableAnimations: true);
    await fill(t);
    await tap(t, 'Kiểm tra và thêm', settle: false);
    final indicator = t.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(indicator.value, KSpinner.stillFill);
    await tap(t, 'Huỷ');
    f.delay!.complete();
    await t.pumpAndSettle();
  });

  testWidgets(
    'removing the last folder with saved pending tracks keeps Resume visible',
    (t) async {
      final uid = await f.add('webdav');
      f.probes[''] = const ScanProbe(caps: caps);
      f.files[''] = [
        for (var i = 0; i < 4; i++)
          RemoteEntry(locator: 'song$i', name: 'song$i'),
      ];
      final connections = testCloudConnections((_, _) => f);
      final sync = CloudSyncController(
        f.db,
        () => connections,
        (_) => EnrichRunner(
          f.db,
          (track, _) async => TagRead(path: track.locator),
        ),
        network: () =>
            const CloudNetwork(metered: false, useMeteredData: false),
        interval: () => const Duration(days: 1),
        maintenance: () async {},
      );
      addTearDown(sync.dispose);
      final realRepo = CloudAccountRepository(
        f.db,
        sync.connections(),
        sync,
        f,
      );
      await f.repo.addLibraryFolder(uid, '');
      await sync.pauseEnrich(uid);
      await sync.trigger(uid);
      expect(sync.status(uid).phase, SyncPhase.enrichPaused);

      final account = await f.repo.accounts.live(uid);
      await f.db.customStatement(
        "UPDATE tracks SET in_library = 1 WHERE source_id = ? AND locator IN ('song0', 'song1')",
        [account.source.id],
      );
      await realRepo.removeLibraryFolder(uid, '');

      final CloudAccountView view = (
        uid: account.source.uid,
        kind: account.source.kind,
        name: account.source.name,
        account: account.source.account,
        root: account.source.root,
        addedAt: account.source.addedAt,
        lastScanAt: account.mount.lastScanAt,
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            extensionRegistryProvider.overrideWithValue(testCloudRegistry),
            cloudSyncProvider.overrideWithValue(sync),
          ],
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            locale: const Locale('vi'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  final status =
                      ref.watch(cloudStatusProvider(uid)).value ??
                      sync.status(uid);
                  return AccountStatusBand(account: view, status: status);
                },
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Đã dừng đọc tag · 0 / 2'), findsOneWidget);
      expect(find.text('Tiếp tục'), findsOneWidget);
    },
  );

  for (final skip in [true, false]) {
    testWidgets(
      'adding WebDAV from different-root banner lands on Online after ${skip ? 'skip' : 'choosing root'} without revisiting old edit draft',
      (t) async {
        final oldUid = await f.add();
        await f.repo.addLibraryFolder(oldUid, 'Albums');
        await start(t, target: oldUid, kind: 'webdav');
        await enter(t, 0, 'https://host/other');
        await tap(t, 'Kiểm tra và lưu');
        expect(
          find.textContaining('Đường này là thư mục khác'),
          findsOneWidget,
        );

        await tap(t, 'Thêm thành tài khoản mới');
        expect(
          router.state.uri.toString(),
          '/online/cloud/webdav/accounts/add',
        );
        await tap(t, 'Kiểm tra và thêm');
        expect(find.text('Chọn thư mục nhạc'), findsOneWidget);
        final newUid = f.selected!;
        expect(newUid, isNot(oldUid));

        await tap(t, skip ? 'Bỏ qua' : 'Dùng thư mục này');
        expect(find.text('home'), findsOneWidget);
        expect(find.text('Chỉnh sửa tài khoản'), findsNothing);
        expect(router.state.uri.path, '/online');
        expect(container.read(cloudKindSettingProvider), 'webdav');
      },
    );
  }

  Future<void> addToPlaylist(int trackId, String uid, String? kind) async {
    await f.db.customStatement(
      'INSERT OR IGNORE INTO playlists(uid,name,kind,created_at,updated_at) VALUES(?,?,?,1,1)',
      [uid, uid, kind],
    );
    await f.db.customStatement(
      "INSERT INTO playlist_entries(uid,playlist_id,track_id,sort_key,added_at,updated_at) "
      "SELECT ?,id,?,'a0',2,2 FROM playlists WHERE uid=?",
      ['e-$uid-$trackId', trackId, uid],
    );
  }

  Future<void> addToSavedAlbum(int sourceId, String uid, int trackId) async {
    final itemId = await f.db.customInsert(
      "INSERT INTO saved_items(uid,kind,source_id,remote_id,snapshot_json,saved_at,updated_at) "
      "VALUES(?,'album',?,'alb-1','{}',1,1)",
      variables: [Variable(uid), Variable(sourceId)],
    );
    await f.db.customStatement(
      'INSERT INTO saved_item_tracks(saved_item_id,track_id,position,kept,added_at) VALUES(?,?,0,0,1)',
      [itemId, trackId],
    );
  }

  Future<int> visibleLibraryRows(int sourceId) async =>
      (await f.db
              .customSelect(
                'SELECT COUNT(*) AS n FROM tracks WHERE source_id=? AND lib=1',
                variables: [Variable(sourceId)],
              )
              .getSingle())
          .read<int>('n');

  testWidgets(
    'WebDAV delete dialog count matches committed visible Library drop across held, saved-album, and one-by-one songs',
    (t) async {
      final uid = await f.add();
      final source = (await f.repo.accounts.live(uid)).source;
      final favId = await addTrack(f.db, source.id, locator: 'Music/fav.mp3');
      final plId = await addTrack(f.db, source.id, locator: 'Music/pl.mp3');
      final queueId = await addTrack(f.db, source.id, locator: 'Music/q.mp3');
      await addTrack(f.db, source.id, locator: 'Music/plain.mp3');
      final presentInLib = await addTrack(
        f.db,
        source.id,
        locator: 'Music/inlib.mp3',
      );
      await f.db.customStatement('UPDATE tracks SET in_library=1 WHERE id=?', [
        presentInLib,
      ]);
      final singleRemote = await addTrack(
        f.db,
        source.id,
        locator: 'Other/single.mp3',
        status: 'remote',
      );
      final albumRemote = await addTrack(
        f.db,
        source.id,
        locator: 'Other/album.mp3',
        status: 'remote',
      );
      await f.db.customStatement(
        'UPDATE tracks SET in_library=1 WHERE id IN (?,?)',
        [singleRemote, albumRemote],
      );
      // 1 ♥ + 1 user playlist stay; saved queue, plain folder, in_library present,
      // single-added remote, and saved-album-only remote all leave (5 total).
      await addToPlaylist(favId, 'fav', 'favorites');
      await addToPlaylist(plId, 'user-pl', null);
      await addToPlaylist(queueId, 'saved-q', 'queue');
      await addToSavedAlbum(source.id, 'dav-saved-alb', albumRemote);

      final before = await visibleLibraryRows(source.id);
      expect(before, 7);

      await start(t, kind: 'webdav', target: uid, realSongCount: true);
      await tap(t, 'Xoá tài khoản');
      expect(find.textContaining('5 bài rời thư viện'), findsOneWidget);
      expect(find.textContaining('7 bài rời thư viện'), findsNothing);

      await t.tap(
        find.descendant(
          of: find.byType(KDestructiveButton),
          matching: find.text('Xoá tài khoản'),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('5 bài rời thư viện'), findsOneWidget);
      final after = await visibleLibraryRows(source.id);
      expect(before - after, 5);
      expect(after, 2);
      expect(
        await f.db
            .customSelect(
              'SELECT COUNT(*) AS n FROM saved_items WHERE source_id=?',
              variables: [Variable(source.id)],
            )
            .map((r) => r.read<int>('n'))
            .getSingle(),
        0,
      );
    },
  );

  testWidgets(
    'WebDAV delete omits leaving count when every song is held by favorites',
    (t) async {
      final uid = await f.add();
      final source = (await f.repo.accounts.live(uid)).source;
      final a = await addTrack(f.db, source.id, locator: 'Music/a.mp3');
      final b = await addTrack(f.db, source.id, locator: 'Music/b.mp3');
      await addToPlaylist(a, 'fav', 'favorites');
      await addToPlaylist(b, 'fav', 'favorites');
      final before = await visibleLibraryRows(source.id);

      await start(t, kind: 'webdav', target: uid, realSongCount: true);
      await tap(t, 'Xoá tài khoản');
      expect(find.textContaining('bài rời thư viện'), findsNothing);
      expect(
        find.bySemanticsLabel(
          RegExp(RegExp.escape('Bài đã ♥ hoặc trong playlist vẫn ở lại, mờ')),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('cho tới khi bạn thêm lại tài khoản này')),
        findsOneWidget,
      );
      await t.tap(
        find.descendant(
          of: find.byType(KDestructiveButton),
          matching: find.text('Xoá tài khoản'),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('bài rời thư viện'), findsNothing);
      expect(before - await visibleLibraryRows(source.id), 0);
    },
  );

  testWidgets(
    'Subsonic delete dialog count matches committed visible Library drop across held, saved-album, and one-by-one songs',
    (t) async {
      final uid = await f.add('subsonic');
      final source = (await f.repo.accounts.live(uid)).source;
      final favId = await addTrack(
        f.db,
        source.id,
        locator: 'sub-fav',
        status: 'remote',
      );
      final plId = await addTrack(
        f.db,
        source.id,
        locator: 'sub-pl',
        status: 'remote',
      );
      final albumOnlyId = await addTrack(
        f.db,
        source.id,
        locator: 'sub-album',
        status: 'remote',
      );
      final singleAddedId = await addTrack(
        f.db,
        source.id,
        locator: 'sub-single',
        status: 'remote',
      );
      final historyOnlyId = await addTrack(
        f.db,
        source.id,
        locator: 'sub-history',
        status: 'remote',
      );
      await f.db.customStatement(
        'UPDATE tracks SET in_library=1 WHERE id IN (?,?,?,?)',
        [favId, plId, albumOnlyId, singleAddedId],
      );
      await addToPlaylist(favId, 'fav', 'favorites');
      await addToPlaylist(plId, 'user-pl', null);
      await addToSavedAlbum(source.id, 'sub-saved-alb', albumOnlyId);

      final before = await visibleLibraryRows(source.id);
      expect(before, 4);

      await start(t, target: uid, realSongCount: true);
      await tap(t, 'Xoá tài khoản');
      expect(
        find.textContaining('2 bài đã thêm vào Thư viện sẽ rời thư viện'),
        findsOneWidget,
      );
      expect(find.textContaining('4 bài đã thêm'), findsNothing);

      await t.tap(
        find.descendant(
          of: find.byType(KDestructiveButton),
          matching: find.text('Xoá tài khoản'),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('2 bài rời thư viện'), findsOneWidget);
      final after = await visibleLibraryRows(source.id);
      expect(before - after, 2);
      expect(after, 2);
      expect(
        await f.db
            .customSelect(
              'SELECT COUNT(*) AS n FROM saved_items WHERE source_id=?',
              variables: [Variable(source.id)],
            )
            .map((r) => r.read<int>('n'))
            .getSingle(),
        0,
      );
      // Track rows remain so history keeps song names.
      final keptForHistory = await (f.db.select(
        f.db.tracks,
      )..where((r) => r.id.isIn([singleAddedId, historyOnlyId]))).get();
      expect(keptForHistory, hasLength(2));
    },
  );

  testWidgets(
    'Subsonic delete omits leaving count when all added songs are held and shows empty copy when none added',
    (t) async {
      final heldUid = await f.add('subsonic', 'https://held.example/sub');
      final heldSource = (await f.repo.accounts.live(heldUid)).source;
      final a = await addTrack(
        f.db,
        heldSource.id,
        locator: 'sub-h1',
        status: 'remote',
      );
      final b = await addTrack(
        f.db,
        heldSource.id,
        locator: 'sub-h2',
        status: 'remote',
      );
      await f.db.customStatement(
        'UPDATE tracks SET in_library=1 WHERE id IN (?,?)',
        [a, b],
      );
      await addToPlaylist(a, 'fav', 'favorites');
      await addToPlaylist(b, 'user-pl', null);

      await start(t, target: heldUid, realSongCount: true);
      await tap(t, 'Xoá tài khoản');
      expect(find.textContaining('bài đã thêm'), findsNothing);
      expect(
        find.bySemanticsLabel(
          RegExp(RegExp.escape('Bài đã ♥ hoặc trong playlist vẫn ở lại, mờ')),
        ),
        findsOneWidget,
      );
      await tap(t, 'Huỷ');

      final emptyUid = await f.add('subsonic', 'https://empty.example/sub');
      final emptySource = (await f.repo.accounts.live(emptyUid)).source;
      // History-only remote track (in_library=0) is not in the Library.
      await addTrack(
        f.db,
        emptySource.id,
        locator: 'sub-hist',
        status: 'remote',
      );
      unawaited(router.push('/online/cloud/subsonic/accounts/$emptyUid'));
      await t.pumpAndSettle();
      await tap(t, 'Xoá tài khoản');
      expect(
        find.text('Chưa có bài nào của tài khoản này trong Thư viện.'),
        findsOneWidget,
      );
      expect(find.textContaining('Bài đã ♥'), findsNothing);
    },
  );

  testWidgets(
    'delete account handles count failure and shows failure toast without throwing',
    (t) async {
      final logs = <LogRecord>[];
      final sub = Logger('cloud.delete_account').onRecord.listen(logs.add);
      addTearDown(sub.cancel);
      final uid = await f.add();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(420, 1000);
      addTearDown(t.view.reset);
      router = GoRouter(
        initialLocation: '/online',
        routes: [
          GoRoute(
            path: '/online',
            builder: (_, _) => const Scaffold(body: Text('home')),
            routes: cloudRoutes(testCloudRegistry),
          ),
        ],
      );
      addTearDown(router.dispose);
      container = ProviderContainer(
        overrides: [
          extensionRegistryProvider.overrideWithValue(testCloudRegistry),
          appDatabaseProvider.overrideWithValue(f.db),
          cloudAccountRepositoryProvider.overrideWithValue(f.repo),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          cloudStatusProvider.overrideWith(
            (_, _) => Stream.value(const CloudSyncStatus(SyncPhase.idle)),
          ),
          cloudSongCountProvider.overrideWith((_, _) => Stream.value(0)),
          cloudDeleteSongCountsProvider.overrideWith(
            (_, _) => Future<CloudAccountDeleteCounts>.error(
              StateError('count failed'),
            ),
          ),
          cloudLibraryFoldersProvider.overrideWith(
            (_, _) => Stream.value(const []),
          ),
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
            builder: (context, child) => Scaffold(body: child),
          ),
        ),
      );
      await t.pumpAndSettle();
      unawaited(router.push('/online/cloud/webdav/accounts/$uid'));
      await t.pumpAndSettle();

      await tap(t, 'Xoá tài khoản');
      expect(t.takeException(), isNull);
      expect(find.text('Xoá tài khoản “host”?'), findsNothing);
      expect(find.text('Không thực hiện được thao tác'), findsOneWidget);
      expect(
        logs.any(
          (r) => r.level >= Level.WARNING && r.message.contains('StateError'),
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'delete account logs warning when removal fails after the account has already left the list',
    (t) async {
      final logs = <LogRecord>[];
      final sub = Logger('cloud.delete_account').onRecord.listen(logs.add);
      addTearDown(sub.cancel);
      final uid = await f.add();
      final pruneEntered = Completer<void>();
      final lateFail = Completer<void>();
      addTearDown(() {
        if (!lateFail.isCompleted) lateFail.complete();
      });
      final repo = _PostCommitFailRepo(f, pruneEntered, lateFail.future);

      await start(
        t,
        kind: 'webdav',
        target: uid,
        repoOverride: repo,
        realSongCount: true,
      );
      await tap(t, 'Xoá tài khoản');
      await t.tap(
        find.descendant(
          of: find.byType(KDestructiveButton),
          matching: find.text('Xoá tài khoản'),
        ),
      );
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 10));
      // Page already popped on commit while post-commit pruning is still running.
      expect(find.text('Chỉnh sửa tài khoản'), findsNothing);
      expect(f.stops, 1);
      expect(pruneEntered.isCompleted, isTrue);

      lateFail.completeError(StateError('late prune failure'));
      await t.pump(const Duration(milliseconds: 1));
      expect(t.takeException(), isNull);
      expect(
        logs.where(
          (r) => r.level >= Level.WARNING && r.message.contains('StateError'),
        ),
        hasLength(1),
      );
    },
  );
}

/// Counts the rescans; holds them or fails on demand.
class _Sync implements CloudSyncController {
  int rescans = 0;
  Completer<void>? hold;
  Object? error;

  @override
  Future<void> fullRescan(String uid, {bool allowMetered = false}) async {
    rescans++;
    await hold?.future;
    if (error case final e?) throw e;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The app's sources, with the folder one signing out of a server session.
ExtensionRegistry _signOutRegistry({ProFeature? requiredFeature}) {
  final base = testCloudRegistry.cloudSource('webdav')!;
  return ExtensionRegistry()..addCloudSource(
    CloudSourceEntry(
      source: base.source,
      name: base.name,
      shortName: base.shortName,
      icon: base.icon,
      hint: base.hint,
      emptyText: base.emptyText,
      accountPage: base.accountPage,
      requiredFeature: requiredFeature,
      signOut: CloudSignOutTexts(
        lead: (_) => 'Hilody đăng xuất khỏi máy chủ.',
        kept: (_) => 'App kia không đổi.',
        failed: (_) => 'Tắt phiên ở Thiết bị.',
        done: (_, name) => 'Đã xoá “$name” và đăng xuất',
      ),
    ),
  );
}

class _SignOutRepo extends CloudAccountRepository {
  _SignOutRepo(Fixture f, this._server, this._ended)
    : super(f.db, f.repo.connections, f, f);
  final Future<void> _server;
  final bool _ended;
  int removes = 0;

  @override
  Future<bool> remove(String uid, {void Function(bool)? onSignOut}) async {
    removes++;
    await _server;
    onSignOut?.call(_ended);
    await sync.exclusive(
      uid,
      () => db.transaction(() async {
        final src = (await accounts.live(uid)).source;
        await removeSource(db, src.id, DateTime.now().millisecondsSinceEpoch);
      }),
    );
    return _ended;
  }
}

class _PostCommitFailRepo extends CloudAccountRepository {
  _PostCommitFailRepo(Fixture f, this._entered, this._afterCommit)
    : super(f.db, f.repo.connections, f, f);
  final Completer<void> _entered;
  final Future<void> _afterCommit;

  @override
  Future<bool> remove(String uid, {void Function(bool)? onSignOut}) async {
    await sync.exclusive(
      uid,
      () => db.transaction(() async {
        final src = (await accounts.live(uid)).source;
        await removeSource(db, src.id, DateTime.now().millisecondsSinceEpoch);
      }),
    );
    if (!_entered.isCompleted) _entered.complete();
    await _afterCommit;
    return true;
  }
}

class _SlowDuplicateRepo extends CloudAccountRepository {
  _SlowDuplicateRepo(Fixture f, Future<void> gate, Completer<void> entered)
    : _accounts = _GatedAccountsQuery(f.db, gate, entered),
      super(f.db, f.repo.connections, f, f);
  final CloudAccountsQuery _accounts;
  @override
  CloudAccountsQuery get accounts => _accounts;
}

class _GatedAccountsQuery extends CloudAccountsQuery {
  _GatedAccountsQuery(super.db, this.gate, this.entered);
  final Future<void> gate;
  final Completer<void> entered;
  @override
  Future<CloudAccount> live(String uid) async {
    if (!entered.isCompleted) entered.complete();
    await gate;
    return super.live(uid);
  }
}
