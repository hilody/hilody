import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/online/ui/cloud/accounts/library_section.dart';
import 'package:hilody/src/online/ui/cloud/cloud_folder_picker_page.dart';
import 'package:hilody/src/online/ui/cloud/cloud_routes.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/cloud/fixture.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';

class _PickerServer extends Fixture {
  Map<String?, List<CloudFolder>> tree = const {
    null: [
      CloudFolder(id: 'Music', name: 'Music'),
      CloudFolder(id: 'Podcasts', name: 'Podcasts'),
    ],
    'Music': [
      CloudFolder(id: 'Music/Albums', name: 'Albums'),
      CloudFolder(id: 'Music/Jazz', name: 'Jazz'),
    ],
  };

  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) async => Ok(CloudFolderPage(folders: tree[folderId] ?? const []));
}

class _FailingRemoveRepo extends CloudAccountRepository {
  _FailingRemoveRepo(Fixture f) : super(f.db, f.repo.connections, f, f);

  @override
  Future<void> removeLibraryFolder(String uid, String key) async {
    throw StateError('https://secret.example/dav remove failed');
  }
}

class _SpyRemoveRepo extends CloudAccountRepository {
  _SpyRemoveRepo(Fixture f) : super(f.db, f.repo.connections, f, f);
  int removeCalls = 0;

  @override
  Future<void> removeLibraryFolder(String uid, String key) async {
    removeCalls++;
    return super.removeLibraryFolder(uid, key);
  }
}

void main() {
  late _PickerServer f;
  late GoRouter router;
  late ProviderContainer container;

  setUp(() {
    f = _PickerServer();
    addTearDown(f.db.close);
  });

  Future<void> openEdit(
    WidgetTester t, {
    required String kind,
    required String uid,
    CloudSyncStatus status = const CloudSyncStatus(SyncPhase.idle),
    int songCount = 0,
    double scale = 1,
    double width = 420,
    bool disableAnimations = false,
    bool settle = true,
    CloudAccountRepository? repoOverride,
    List<Override> extraOverrides = const [],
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
          routes: cloudRoutes(testCloudRegistry),
        ),
      ],
    );
    addTearDown(router.dispose);

    container = ProviderContainer(
      overrides: [
        extensionRegistryProvider.overrideWithValue(testCloudRegistry),
        appDatabaseProvider.overrideWithValue(f.db),
        cloudAccountRepositoryProvider.overrideWithValue(
          repoOverride ?? f.repo,
        ),
        cloudStorageProvider.overrideWith((_, _) => f),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        cloudStatusProvider.overrideWith((_, _) => Stream.value(status)),
        cloudSongCountProvider.overrideWith((_, _) => Stream.value(songCount)),
        ...extraOverrides,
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
            child: Scaffold(body: child),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    router.push('/online/cloud/$kind/accounts/${Uri.encodeComponent(uid)}');
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump();
      await t.pump();
    }
  }

  Future<void> tapText(WidgetTester t, String label) async {
    final target = find.text(label).last;
    await t.ensureVisible(target);
    await t.pump();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets('Subsonic edit page omits the Library section completely', (
    t,
  ) async {
    final uid = await f.add('subsonic');
    await openEdit(t, kind: 'subsonic', uid: uid);

    expect(find.byType(CloudLibrarySection), findsNothing);
    expect(find.text('Thư viện'), findsNothing);
    expect(find.text('Thêm thư mục'), findsNothing);
  });

  for (final phase in [SyncPhase.idle, SyncPhase.noLibraryFolders]) {
    testWidgets(
      'WebDAV edit page shows empty Library sentence once for ${phase.name}',
      (t) async {
        final uid = await f.add('webdav');
        await openEdit(
          t,
          kind: 'webdav',
          uid: uid,
          status: CloudSyncStatus(phase),
        );

        expect(find.byType(CloudLibrarySection), findsOneWidget);
        expect(find.text('Thư viện'), findsOneWidget);
        expect(find.text('Chưa có thư mục nào trong Thư viện'), findsNothing);
        expect(
          find.textContaining('Chưa có thư mục nào trong Thư viện'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Chưa có thư mục nào trong Thư viện. Thêm ở đây, hoặc ⋮ › Thêm vào thư viện trên một thư mục ở trang WebDAV.',
          ),
          findsOneWidget,
        );
        expect(find.text('Thêm thư mục'), findsOneWidget);
        expect(find.byType(SetupPathRow), findsNothing);
      },
    );
  }

  testWidgets(
    'WebDAV edit page lists single and multiple folders with synced subtitle',
    (t) async {
      final uid = (await f.repo.add(
        'webdav',
        'https://host/dav',
        'an',
        'secret',
        'Nextcloud',
      ) as Added).uid;
      await f.repo.addLibraryFolder(uid, 'Music/Albums');
      final syncedAt = DateTime.now()
          .subtract(const Duration(minutes: 5))
          .millisecondsSinceEpoch;
      await openEdit(
        t,
        kind: 'webdav',
        uid: uid,
        status: CloudSyncStatus(SyncPhase.idle, lastSyncAt: syncedAt),
        songCount: 2418,
      );

      expect(find.text('Thư viện'), findsOneWidget);
      expect(find.text('Đã đồng bộ 5 phút trước · 2.418 bài'), findsOneWidget);
      expect(find.byType(SetupPathRow), findsOneWidget);
      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('Nextcloud › Music › Albums'), findsOneWidget);
      expect(byIconButton('Bỏ khỏi Thư viện: Albums'), findsOneWidget);

      await f.repo.addLibraryFolder(uid, 'Singles');
      await t.pumpAndSettle();

      expect(find.byType(SetupPathRow), findsNWidgets(2));
      expect(find.text('Singles'), findsOneWidget);
      expect(find.text('Nextcloud › Singles'), findsOneWidget);
      expect(byIconButton('Bỏ khỏi Thư viện: Singles'), findsOneWidget);
    },
  );

  testWidgets(
    'root folder key renders whole-account row and removes via confirmation dialog',
    (t) async {
      final uid = (await f.repo.add(
        'webdav',
        'https://host/dav',
        'an',
        'secret',
        'Nextcloud',
      ) as Added).uid;
      await f.repo.addLibraryFolder(uid, '');
      await openEdit(t, kind: 'webdav', uid: uid);

      expect(find.byType(SetupPathRow), findsOneWidget);
      expect(find.text('Cả tài khoản'), findsOneWidget);
      expect(find.text('Nextcloud › /'), findsOneWidget);

      final removeBtn = byIconButton('Bỏ khỏi Thư viện: Cả tài khoản');
      await t.ensureVisible(removeBtn);
      await t.pump();
      await t.tap(removeBtn);
      await t.pumpAndSettle();

      expect(find.text('Bỏ “Nextcloud” khỏi Thư viện?'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Bài trong thư mục này rời thư viện. Bài đã ♥ hoặc trong playlist vẫn ở lại Thư viện. Lịch sử giữ tên bài.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Tệp trên Nextcloud không bị xoá; thư mục vẫn duyệt được ở Trực tuyến.',
        ),
        findsOneWidget,
      );

      await tapText(t, 'Bỏ thư mục');
      expect(find.byType(SetupPathRow), findsNothing);
      expect(find.text('Đã bỏ “Nextcloud” khỏi Thư viện'), findsOneWidget);
      final source = (await f.repo.accounts.live(uid)).source;
      expect(await liveRemoteLibraryFolders(f.db, source.id), isEmpty);
    },
  );

  testWidgets(
    'removing a subfolder confirms retained songs and cancels cleanly before deleting',
    (t) async {
      final uid = (await f.repo.add(
        'webdav',
        'https://host/dav',
        'an',
        'secret',
        'Nextcloud',
      ) as Added).uid;
      await f.repo.addLibraryFolder(uid, 'Music/Albums');
      await openEdit(t, kind: 'webdav', uid: uid);

      final removeBtn = byIconButton('Bỏ khỏi Thư viện: Albums');
      await t.ensureVisible(removeBtn);
      await t.pump();
      await t.tap(removeBtn);
      await t.pumpAndSettle();

      expect(find.text('Bỏ “Albums” khỏi Thư viện?'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RegExp(
            RegExp.escape('Bài đã ♥ hoặc trong playlist vẫn ở lại Thư viện.'),
          ),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Lịch sử giữ tên bài.'), findsOneWidget);

      await tapText(t, 'Huỷ');
      expect(find.byType(SetupPathRow), findsOneWidget);

      await t.ensureVisible(removeBtn);
      await t.pump();
      await t.tap(removeBtn);
      await t.pumpAndSettle();
      await tapText(t, 'Bỏ thư mục');

      expect(find.byType(SetupPathRow), findsNothing);
      expect(find.text('Đã bỏ “Albums” khỏi Thư viện'), findsOneWidget);
      final source = (await f.repo.accounts.live(uid)).source;
      expect(await liveRemoteLibraryFolders(f.db, source.id), isEmpty);
    },
  );

  testWidgets(
    'Add folder opens shared picker with Cancel and adds chosen folder to section',
    (t) async {
      final uid = (await f.repo.add(
        'webdav',
        'https://host/dav',
        'an',
        'secret',
        'Nextcloud',
      ) as Added).uid;
      await openEdit(t, kind: 'webdav', uid: uid);

      await tapText(t, 'Thêm thư mục');
      expect(find.byType(CloudFolderPickerPage), findsOneWidget);
      expect(find.text('Huỷ'), findsOneWidget);
      expect(find.text('Bỏ qua'), findsNothing);

      // Picker auto-opened at Music; choose Albums inside it.
      await tapText(t, 'Albums');
      await tapText(t, 'Dùng thư mục này');

      expect(find.byType(CloudFolderPickerPage), findsNothing);
      expect(find.byType(SetupPathRow), findsOneWidget);
      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('Nextcloud › Music › Albums'), findsOneWidget);
      expect(
        find.text('Đã thêm “Albums” vào Thư viện · đang liệt kê tệp'),
        findsOneWidget,
      );
      expect(find.text('Hoàn tác'), findsOneWidget);
    },
  );

  testWidgets(
    'adding a parent folder merges existing children silently and Undo restores them',
    (t) async {
      final uid = (await f.repo.add(
        'webdav',
        'https://host/dav',
        'an',
        'secret',
        'Nextcloud',
      ) as Added).uid;
      await f.repo.addLibraryFolder(uid, 'Music/Albums');
      await f.repo.addLibraryFolder(uid, 'Music/Jazz');
      await openEdit(t, kind: 'webdav', uid: uid);
      expect(find.byType(SetupPathRow), findsNWidgets(2));

      await tapText(t, 'Thêm thư mục');
      expect(find.byType(CloudFolderPickerPage), findsOneWidget);
      // Picker auto-opens at Music; choosing it merges Music/Albums & Music/Jazz.
      await tapText(t, 'Dùng thư mục này');

      expect(find.byType(CloudFolderPickerPage), findsNothing);
      expect(find.byType(SetupPathRow), findsOneWidget);
      expect(find.text('Music'), findsOneWidget);
      expect(find.text('Nextcloud › Music'), findsOneWidget);
      expect(find.text('Albums'), findsNothing);
      expect(find.text('Jazz'), findsNothing);
      expect(find.text('Hoàn tác'), findsOneWidget);

      await tapText(t, 'Hoàn tác');

      expect(find.byType(SetupPathRow), findsNWidgets(2));
      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('Jazz'), findsOneWidget);
      final source = (await f.repo.accounts.live(uid)).source;
      expect(
        (await liveRemoteLibraryFolders(
          f.db,
          source.id,
        )).map((e) => e.folderKey).toList(),
        ['Music/Albums', 'Music/Jazz'],
      );
    },
  );

  testWidgets(
    'scanning state shows live progress subtitle while keeping folder rows visible',
    (t) async {
      final uid = (await f.repo.add(
        'webdav',
        'https://host/dav',
        'an',
        'secret',
        'Nextcloud',
      ) as Added).uid;
      await f.repo.addLibraryFolder(uid, 'Music/Albums');
      await openEdit(
        t,
        kind: 'webdav',
        uid: uid,
        status: const CloudSyncStatus(SyncPhase.enriching, done: 4, pending: 5),
      );

      expect(
        find.descendant(
          of: find.byType(CloudLibrarySection),
          matching: find.text('Đang đọc tag · 4 / 9'),
        ),
        findsOneWidget,
      );
      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('Thêm thư mục'), findsOneWidget);
    },
  );

  testWidgets('folder list load error logs safely and retries cleanly', (
    t,
  ) async {
    final uid = await f.add('webdav');
    final logs = <LogRecord>[];
    final sub = Logger('cloud.library_section').onRecord.listen(logs.add);
    addTearDown(sub.cancel);

    var attempts = 0;
    await openEdit(
      t,
      kind: 'webdav',
      uid: uid,
      extraOverrides: [
        cloudLibraryFoldersProvider.overrideWith((ref, id) {
          attempts++;
          if (attempts == 1) {
            return Stream<List<RemoteLibraryFolder>>.error(
              StateError('https://secret.example/dav query failed'),
            );
          }
          return Stream.value(const <RemoteLibraryFolder>[]);
        }),
      ],
    );

    expect(find.text('Không tải được mục này.'), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
    expect(
      find.textContaining('Chưa có thư mục nào trong Thư viện'),
      findsNothing,
    );
    final warnings = logs.where((r) => r.level >= Level.WARNING).toList();
    expect(warnings, hasLength(1));
    expect(warnings.single.message, contains('StateError'));
    expect(warnings.single.message, isNot(contains('secret.example')));
    expect(warnings.single.error, isNull);

    await tapText(t, 'Thử lại');
    expect(attempts, 2);
    expect(find.text('Không tải được mục này.'), findsNothing);
    expect(
      find.textContaining('Chưa có thư mục nào trong Thư viện. Thêm ở đây'),
      findsOneWidget,
    );
  });

  testWidgets('remove failure logs safely without secrets and shows snackbar', (
    t,
  ) async {
    final uid = (await f.repo.add(
      'webdav',
      'https://host/dav',
      'an',
      'secret',
      'Nextcloud',
    ) as Added).uid;
    await f.repo.addLibraryFolder(uid, 'Music/Albums');
    final logs = <LogRecord>[];
    final sub = Logger('cloud.library_section').onRecord.listen(logs.add);
    addTearDown(sub.cancel);

    await openEdit(
      t,
      kind: 'webdav',
      uid: uid,
      repoOverride: _FailingRemoveRepo(f),
    );

    final removeBtn = byIconButton('Bỏ khỏi Thư viện: Albums');
    await t.ensureVisible(removeBtn);
    await t.pump();
    await t.tap(removeBtn);
    await t.pumpAndSettle();
    await tapText(t, 'Bỏ thư mục');

    expect(find.text('Không thực hiện được thao tác'), findsOneWidget);
    final warnings = logs.where((r) => r.level >= Level.WARNING).toList();
    expect(warnings, hasLength(1));
    expect(warnings.single.message, contains('StateError'));
    expect(warnings.single.message, isNot(contains('secret.example')));
    expect(warnings.single.error, isNull);
  });

  for (final reduceMotion in [false, true]) {
    testWidgets(
      'delayed folder stream uses shared loading widget without false empty state (reduceMotion=$reduceMotion)',
      (t) async {
        final uid = await f.add('webdav');
        final stream = StreamController<List<RemoteLibraryFolder>>();
        addTearDown(stream.close);

        await openEdit(
          t,
          kind: 'webdav',
          uid: uid,
          disableAnimations: reduceMotion,
          settle: false,
          extraOverrides: [
            cloudLibraryFoldersProvider.overrideWith(
              (ref, id) => stream.stream,
            ),
          ],
        );
        await t.pump();

        expect(find.byType(KFolderPickerLoading), findsOneWidget);
        expect(
          find.textContaining('Chưa có thư mục nào trong Thư viện'),
          findsNothing,
        );
        final indicator = t.widget<CircularProgressIndicator>(
          find.descendant(
            of: find.byType(KFolderPickerLoading),
            matching: find.byType(CircularProgressIndicator),
          ),
        );
        expect(indicator.value, reduceMotion ? KSpinner.stillFill : isNull);

        stream.add(const []);
        await t.pumpAndSettle();

        expect(find.byType(KFolderPickerLoading), findsNothing);
        expect(
          find.textContaining('Chưa có thư mục nào trong Thư viện'),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets(
    'removing a folder aborts cleanly when the account disappears during confirmation',
    (t) async {
      final uid = (await f.repo.add(
        'webdav',
        'https://host/dav',
        'an',
        'secret',
        'Nextcloud',
      ) as Added).uid;
      await f.repo.addLibraryFolder(uid, 'Music/Albums');
      final accounts = StreamController<List<CloudAccountView>>();
      addTearDown(accounts.close);
      final spy = _SpyRemoveRepo(f);
      final row = (await f.repo.accounts.live(uid)).source;

      await openEdit(
        t,
        kind: 'webdav',
        uid: uid,
        repoOverride: spy,
        settle: false,
        extraOverrides: [
          cloudAccountsProvider.overrideWith((_) => accounts.stream),
        ],
      );
      accounts.add([
        (
          uid: uid,
          kind: 'webdav',
          name: row.name,
          root: row.root,
          account: row.account,
          addedAt: row.addedAt,
          lastScanAt: null,
        ),
      ]);
      await t.pumpAndSettle();

      final removeBtn = byIconButton('Bỏ khỏi Thư viện: Albums');
      await t.ensureVisible(removeBtn);
      await t.pump();
      await t.tap(removeBtn);
      await t.pumpAndSettle();
      expect(find.text('Bỏ “Albums” khỏi Thư viện?'), findsOneWidget);

      accounts.add(const []);
      await t.pump();

      await tapText(t, 'Bỏ thư mục');
      expect(spy.removeCalls, 0);
      expect(t.takeException(), isNull);
    },
  );

  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'long Vietnamese folder paths fit at 200 percent text scale (width $width)',
      (t) async {
        final uid = (await f.repo.add(
          'webdav',
          'https://host/dav',
          'an',
          'secret',
          'Máy chủ lưu trữ âm nhạc chất lượng cao của gia đình',
        ) as Added).uid;
        await f.repo.addLibraryFolder(
          uid,
          'Bộ sưu tập âm nhạc/Nhạc lossless chất lượng cao/Đĩa nhạc yêu thích năm 2026',
        );
        await openEdit(t, kind: 'webdav', uid: uid, width: width, scale: 2);

        await t.scrollUntilVisible(
          find.text('Thêm thư mục'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        expect(find.text('Thư viện'), findsOneWidget);
        expect(find.text('Đĩa nhạc yêu thích năm 2026'), findsOneWidget);
        expect(find.text('Thêm thư mục'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
}
