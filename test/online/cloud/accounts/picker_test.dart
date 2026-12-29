import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/online/ui/cloud/cloud_folder_picker_page.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/cloud/fixture.dart';
import '../../../screens/first_run/support/first_run_host.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/memory_settings_store.dart';

class _FakeRepo extends Fake implements CloudAccountRepository {
  _FakeRepo(this.onAdd, {this.onUndo});
  final Future<AddFolderResult> Function(String uid, String key) onAdd;
  final Future<bool> Function(String uid, FolderReceipt receipt)? onUndo;

  @override
  Future<AddFolderResult> addLibraryFolder(
    String uid,
    String key, {
    String? displayPath,
  }) => onAdd(uid, key);

  @override
  Future<bool> undoAdd(String uid, FolderReceipt receipt) =>
      onUndo?.call(uid, receipt) ?? Future.value(true);
}

class _Server extends Fixture {
  Completer<void>? wait;
  bool failed = false;
  List<CloudFolder>? rootFolders;
  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) async {
    await wait?.future;
    if (failed) return const Err(SourceError(SourceErrorKind.unreachable));
    return Ok(
      CloudFolderPage(
        folders: switch (folderId) {
          null => rootFolders ?? const [CloudFolder(id: 'abc', name: 'Music')],
          'abc' => const [CloudFolder(id: 'different', name: 'Đĩa nhạc')],
          _ => const [],
        },
      ),
    );
  }
}

void main() {
  late _Server server;
  setUp(() {
    server = _Server();
    addTearDown(server.db.close);
  });
  Future<FirstRunHarness> start(
    WidgetTester t,
    Set<String> keys, {
    bool mobile = true,
    bool settle = true,
    List<CloudAccountView>? accounts,
    Stream<List<CloudAccountView>>? accountsStream,
    Stream<List<CloudAccountView>> Function()? accountsStreamFactory,
    Stream<Set<String>>? foldersStream,
    List<Override> extraOverrides = const [],
    Widget? child,
  }) async {
    return pumpFirstRun(
      t,
      android: mobile,
      height: 900,
      settle: settle,
      settings: MemorySettingsStore()..write('app.language', 'vi'),
      child:
          child ??
          const Scaffold(
            body: CloudFolderPickerPage(uid: 'uid', afterAdd: true),
          ),
      overrides: [
        cloudAccountsProvider.overrideWith(
          (_) =>
              accountsStreamFactory?.call() ??
              accountsStream ??
              Stream.value(
                accounts ??
                    [
                      (
                        uid: 'uid',
                        kind: 'webdav',
                        name: 'Nextcloud',
                        root: 'https://host',
                        account: 'a',
                        addedAt: 1,
                        lastScanAt: null,
                      ),
                    ],
              ),
        ),
        cloudStorageProvider.overrideWith((_, _) => server),
        cloudFoldersProvider.overrideWith(
          (_, _) => foldersStream ?? Stream.value(keys),
        ),
        ...extraOverrides,
      ],
    );
  }

  testWidgets('skip after adding says where the account can be browsed', (
    t,
  ) async {
    await start(
      t,
      {},
      extraOverrides: [
        extensionRegistryProvider.overrideWithValue(testCloudRegistry),
      ],
    );
    await t.tap(find.text('Bỏ qua'));
    await t.pump();
    expect(
      find.text(
        'Chưa thêm thư mục nào vào Thư viện · vẫn duyệt được ở trang WebDAV',
      ),
      findsOneWidget,
    );
  });

  for (final mobile in [true, false]) {
    for (final key in ['', 'abc']) {
      testWidgets(
        'covered folder $key disabled including opaque descendants on mobile $mobile',
        (t) async {
          await start(t, {key}, mobile: mobile);
          expect(find.text('Bỏ qua'), findsOneWidget);
          expect(find.text('Đĩa nhạc'), findsOneWidget);
          final primary = t.widget<KFolderPickerBody>(
            find.byType(KFolderPickerBody),
          );
          expect(
            primary.primaryEnabled(
              const KFolderLevel(id: 'abc', title: 'Music'),
            ),
            false,
          );
          await t.tap(find.text('Đĩa nhạc'));
          await t.pumpAndSettle();
          expect(find.textContaining('Không có thư mục con.'), findsOneWidget);
          expect(
            find.text(
              key.isEmpty
                  ? 'Đã trong Thư viện (cả tài khoản)'
                  : 'Đã trong Thư viện (từ Music)',
            ),
            findsOneWidget,
          );
        },
      );
    }
  }
  testWidgets('loading then failed request retries the same folder', (t) async {
    server.wait = Completer();
    server.failed = true;
    final host = await start(t, {}, settle: false);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Đang tải…'), findsOneWidget);
    server.wait!.complete();
    await t.pumpAndSettle();
    expect(find.text('Không tải được thư mục này.'), findsOneWidget);
    server.failed = false;
    await t.tap(find.text('Thử lại'));
    await t.pumpAndSettle();
    expect(find.text('Đĩa nhạc'), findsOneWidget);
    expect(find.text('Dùng thư mục này'), findsOneWidget);
    host.container.invalidate(cloudSyncProvider);
    await t.pump();
  });

  testWidgets(
    'mobile root picker displays root folder caption without up target',
    (t) async {
      server.rootFolders = const [CloudFolder(id: 'albums', name: 'Albums')];
      await start(t, {}, mobile: true);
      expect(find.text('Thư mục gốc'), findsOneWidget);
      expect(find.text('Nextcloud'), findsOneWidget);
      expect(find.byIcon(KIcons.cloud), findsOneWidget);
      final header = t.widget<KFolderHeader>(find.byType(KFolderHeader));
      expect(header.parentPath, 'Thư mục gốc');
      expect(header.onUp, isNull);
    },
  );

  testWidgets('dismiss and back are blocked while saving a chosen folder', (
    t,
  ) async {
    // Non-Music root keeps the picker at root so system Back targets the
    // picker route itself rather than stepping up from an auto-opened child.
    server.rootFolders = const [CloudFolder(id: 'albums', name: 'Albums')];
    final save = Completer<AddFolderResult>();
    final repo = _FakeRepo((_, _) => save.future);
    await start(
      t,
      {},
      extraOverrides: [cloudAccountRepositoryProvider.overrideWithValue(repo)],
      child: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(
                  body: CloudFolderPickerPage(uid: 'uid', afterAdd: true),
                ),
              ),
            ),
            child: const Text('open-picker'),
          ),
        ),
      ),
    );

    // First prove that Back through the picker's navigator pops when idle.
    await t.tap(find.text('open-picker'));
    await t.pumpAndSettle();
    expect(find.text('Dùng thư mục này'), findsOneWidget);
    await Navigator.of(t.element(find.byType(CloudFolderPickerPage)))
        .maybePop();
    await t.pumpAndSettle();
    expect(find.byType(CloudFolderPickerPage), findsNothing);
    expect(find.text('open-picker'), findsOneWidget);

    // Re-open and start a pending save at root.
    await t.tap(find.text('open-picker'));
    await t.pumpAndSettle();
    await t.tap(find.text('Dùng thư mục này'));
    await t.pump();

    // Tapping Skip during save must neither pop nor show the skipped message.
    await t.tap(find.text('Bỏ qua'));
    await t.pumpAndSettle();
    expect(find.byType(CloudFolderPickerPage), findsOneWidget);
    expect(find.textContaining('Chưa thêm thư mục nào'), findsNothing);

    // System back during save must also remain blocked after settling.
    await Navigator.of(t.element(find.byType(CloudFolderPickerPage)))
        .maybePop();
    await t.pumpAndSettle();
    expect(find.byType(CloudFolderPickerPage), findsOneWidget);

    // Completing the commit closes the picker route cleanly.
    save.complete(
      const FolderAdded((
        folderId: 1,
        updatedAt: 1,
        absorbedChildKeys: [],
        revivedTombstone: false,
      )),
    );
    await t.pumpAndSettle();
    expect(find.byType(CloudFolderPickerPage), findsNothing);
    expect(find.text('open-picker'), findsOneWidget);
    expect(
      find.textContaining('Đã thêm “Nextcloud” vào Thư viện'),
      findsOneWidget,
    );
  });

  testWidgets(
    'dismiss and back stay blocked during a pending save when account disappears',
    (t) async {
      server.rootFolders = const [CloudFolder(id: 'albums', name: 'Albums')];
      const account = (
        uid: 'uid',
        kind: 'webdav',
        name: 'Nextcloud',
        root: 'https://host',
        account: 'a',
        addedAt: 1,
        lastScanAt: null,
      );
      final accountsStream = StreamController<List<CloudAccountView>>();
      addTearDown(accountsStream.close);
      final save = Completer<AddFolderResult>();
      final repo = _FakeRepo((_, _) => save.future);
      await start(
        t,
        {},
        accountsStream: accountsStream.stream,
        extraOverrides: [
          cloudAccountRepositoryProvider.overrideWithValue(repo),
        ],
        settle: false,
        child: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(
                    body: CloudFolderPickerPage(uid: 'uid', afterAdd: true),
                  ),
                ),
              ),
              child: const Text('open-picker'),
            ),
          ),
        ),
      );
      accountsStream.add([account]);
      await t.pumpAndSettle();

      await t.tap(find.text('open-picker'));
      await t.pumpAndSettle();
      await t.tap(find.text('Dùng thư mục này'));
      await t.pump();

      accountsStream.add(const []);
      await t.pumpAndSettle();
      expect(find.text('Không tải được thư mục này.'), findsOneWidget);
      expect(
        t.getSemantics(find.widgetWithText(TextButton, 'Bỏ qua')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );

      await t.tap(find.text('Bỏ qua'));
      await t.pumpAndSettle();
      expect(find.byType(CloudFolderPickerPage), findsOneWidget);

      await Navigator.of(t.element(find.byType(CloudFolderPickerPage)))
          .maybePop();
      await t.pumpAndSettle();
      expect(find.byType(CloudFolderPickerPage), findsOneWidget);

      save.complete(
        const FolderAdded((
          folderId: 1,
          updatedAt: 1,
          absorbedChildKeys: [],
          revivedTombstone: false,
        )),
      );
      await t.pumpAndSettle();
      expect(find.byType(CloudFolderPickerPage), findsNothing);
    },
  );

  testWidgets(
    'dismiss and back stay blocked during a pending save when folders provider fails',
    (t) async {
      server.rootFolders = const [CloudFolder(id: 'albums', name: 'Albums')];
      final foldersStream = StreamController<Set<String>>();
      addTearDown(foldersStream.close);
      final save = Completer<AddFolderResult>();
      final repo = _FakeRepo((_, _) => save.future);
      await start(
        t,
        {},
        foldersStream: foldersStream.stream,
        extraOverrides: [
          cloudAccountRepositoryProvider.overrideWithValue(repo),
        ],
        settle: false,
        child: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(
                    body: CloudFolderPickerPage(uid: 'uid', afterAdd: true),
                  ),
                ),
              ),
              child: const Text('open-picker'),
            ),
          ),
        ),
      );
      foldersStream.add(const {});
      await t.pumpAndSettle();

      await t.tap(find.text('open-picker'));
      await t.pumpAndSettle();
      await t.tap(find.text('Dùng thư mục này'));
      await t.pump();

      foldersStream.addError(StateError('db error'));
      await t.pumpAndSettle();
      expect(find.byType(KErrorAction), findsOneWidget);
      expect(
        t.getSemantics(find.byType(KErrorAction)),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      expect(
        t.getSemantics(find.widgetWithText(TextButton, 'Bỏ qua')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );

      await t.tap(find.byType(KErrorAction));
      await t.pumpAndSettle();
      expect(find.byType(KErrorAction), findsOneWidget);

      await t.tap(find.text('Bỏ qua'));
      await t.pumpAndSettle();
      expect(find.byType(CloudFolderPickerPage), findsOneWidget);

      await Navigator.of(t.element(find.byType(CloudFolderPickerPage)))
          .maybePop();
      await t.pumpAndSettle();
      expect(find.byType(CloudFolderPickerPage), findsOneWidget);

      save.complete(
        const FolderAdded((
          folderId: 2,
          updatedAt: 2,
          absorbedChildKeys: [],
          revivedTombstone: false,
        )),
      );
      await t.pumpAndSettle();
      expect(find.byType(CloudFolderPickerPage), findsNothing);
    },
  );

  testWidgets(
    'back stays blocked during a pending save when picker transitions to loading',
    (t) async {
      server.rootFolders = const [CloudFolder(id: 'albums', name: 'Albums')];
      const account = (
        uid: 'uid',
        kind: 'webdav',
        name: 'Nextcloud',
        root: 'https://host',
        account: 'a',
        addedAt: 1,
        lastScanAt: null,
      );
      var subCount = 0;
      final firstAccounts = StreamController<List<CloudAccountView>>();
      final secondAccounts = StreamController<List<CloudAccountView>>();
      addTearDown(() {
        unawaited(firstAccounts.close());
        unawaited(secondAccounts.close());
      });
      final save = Completer<AddFolderResult>();
      final repo = _FakeRepo((_, _) => save.future);
      final host = await start(
        t,
        {},
        accountsStreamFactory: () {
          subCount++;
          return subCount == 1 ? firstAccounts.stream : secondAccounts.stream;
        },
        extraOverrides: [
          cloudAccountRepositoryProvider.overrideWithValue(repo),
        ],
        settle: false,
        child: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(
                    body: CloudFolderPickerPage(uid: 'uid', afterAdd: true),
                  ),
                ),
              ),
              child: const Text('open-picker'),
            ),
          ),
        ),
      );
      firstAccounts.add([account]);
      await t.pumpAndSettle();

      await t.tap(find.text('open-picker'));
      await t.pumpAndSettle();
      await t.tap(find.text('Dùng thư mục này'));
      await t.pump();

      // Account disappears and then reloads, putting the picker into its
      // loading branch while the save is still in flight.
      firstAccounts.add(const []);
      await t.pump();
      host.container.invalidate(cloudAccountsProvider);
      await t.pump();
      await t.pump();
      expect(find.byType(KProgressBar), findsOneWidget);

      await Navigator.of(t.element(find.byType(CloudFolderPickerPage)))
          .maybePop();
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(CloudFolderPickerPage), findsOneWidget);
      expect(find.byType(KProgressBar), findsOneWidget);

      save.complete(
        const FolderAdded((
          folderId: 3,
          updatedAt: 3,
          absorbedChildKeys: [],
          revivedTombstone: false,
        )),
      );
      await t.pumpAndSettle();
      expect(find.byType(CloudFolderPickerPage), findsNothing);
    },
  );

  testWidgets('AlreadyCovered shows existing coverage instead of added toast', (
    t,
  ) async {
    final repo = _FakeRepo((_, _) async => const AlreadyCovered(''));
    await start(
      t,
      {},
      extraOverrides: [cloudAccountRepositoryProvider.overrideWithValue(repo)],
    );

    await t.tap(find.text('Dùng thư mục này'));
    await t.pumpAndSettle();

    expect(find.text('Đã trong Thư viện (cả tài khoản)'), findsOneWidget);
    expect(find.textContaining('Đã thêm'), findsNothing);
    expect(find.byType(CloudFolderPickerPage), findsOneWidget);
  });

  testWidgets('missing account shows error with dismiss instead of spinner', (
    t,
  ) async {
    await start(t, {}, accounts: const []);
    expect(find.byType(KProgressBar), findsNothing);
    expect(find.text('Không tải được thư mục này.'), findsOneWidget);
    expect(find.text('Bỏ qua'), findsOneWidget);
    expect(find.byType(SafeArea), findsOneWidget);
  });

  testWidgets('unexpected save failure logs type warning and unlocks retry', (
    t,
  ) async {
    final logs = <LogRecord>[];
    final sub = Logger('cloud.folder_picker').onRecord.listen(logs.add);
    addTearDown(sub.cancel);
    var attempts = 0;
    final repo = _FakeRepo((_, _) async {
      attempts++;
      if (attempts == 1) throw StateError('disk full');
      return const FolderAdded((
        folderId: 1,
        updatedAt: 1,
        absorbedChildKeys: [],
        revivedTombstone: false,
      ));
    });
    await start(
      t,
      {},
      extraOverrides: [cloudAccountRepositoryProvider.overrideWithValue(repo)],
      child: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(
                  body: CloudFolderPickerPage(uid: 'uid', afterAdd: true),
                ),
              ),
            ),
            child: const Text('open-picker'),
          ),
        ),
      ),
    );
    await t.tap(find.text('open-picker'));
    await t.pumpAndSettle();

    await t.tap(find.text('Dùng thư mục này'));
    await t.pumpAndSettle();

    expect(find.text('Không tải được thư mục này.'), findsOneWidget);
    final warnings = logs.where((r) => r.level >= Level.WARNING).toList();
    expect(warnings, hasLength(1));
    expect(warnings.single.message, contains('StateError'));
    expect(warnings.single.error, isNull);

    // Retry actually executes a second write and closes cleanly.
    await t.tap(find.text('Dùng thư mục này'));
    await t.pumpAndSettle();
    expect(attempts, 2);
    expect(find.byType(CloudFolderPickerPage), findsNothing);
    expect(find.textContaining('Đã thêm “Music” vào Thư viện'), findsOneWidget);
  });

  testWidgets(
    'undo after adding folder calls undoAdd and reports stale receipt',
    (t) async {
      FolderReceipt? undone;
      const receipt = (
        folderId: 7,
        updatedAt: 99,
        absorbedChildKeys: ['abc/child'],
        revivedTombstone: false,
      );
      final repo = _FakeRepo(
        (_, _) async => const FolderAdded(receipt),
        onUndo: (_, r) async {
          undone = r;
          return false;
        },
      );
      await start(
        t,
        {},
        extraOverrides: [
          cloudAccountRepositoryProvider.overrideWithValue(repo),
        ],
        child: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      const Scaffold(body: CloudFolderPickerPage(uid: 'uid')),
                ),
              ),
              child: const Text('open-picker'),
            ),
          ),
        ),
      );
      await t.tap(find.text('open-picker'));
      await t.pumpAndSettle();
      expect(find.text('Huỷ'), findsOneWidget);

      await t.tap(find.text('Dùng thư mục này'));
      await t.pumpAndSettle();
      expect(find.byType(CloudFolderPickerPage), findsNothing);
      expect(find.text('Hoàn tác'), findsOneWidget);

      await t.tap(find.text('Hoàn tác'));
      await t.pumpAndSettle();
      expect(undone, receipt);
      expect(
        find.text('Không thể hoàn tác vì danh sách thư mục đã thay đổi'),
        findsOneWidget,
      );
    },
  );
}
