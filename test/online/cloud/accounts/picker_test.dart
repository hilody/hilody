import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/online/ui/cloud/cloud_folder_picker_page.dart';
import 'package:hilody/src/storage/domain/cloud/cloud_folder.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/cloud/fixture.dart';
import '../../../screens/first_run/support/first_run_host.dart';
import '../../../support/memory_settings_store.dart';

class _FakeRepo extends Fake implements CloudAccountRepository {
  _FakeRepo(this.onAdd);
  final Future<AddFolderResult> Function(String uid, String key) onAdd;

  @override
  Future<AddFolderResult> addLibraryFolder(String uid, String key) =>
      onAdd(uid, key);
}

class _Server extends Fixture {
  Completer<void>? wait;
  bool failed = false;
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
          null => const [CloudFolder(id: 'abc', name: 'Music')],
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
          (_) => Stream.value(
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
        cloudFoldersProvider.overrideWith((_, _) => Stream.value(keys)),
        ...extraOverrides,
      ],
    );
  }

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

  testWidgets('dismiss and back are blocked while saving a chosen folder', (
    t,
  ) async {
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

    await t.tap(find.text('open-picker'));
    await t.pumpAndSettle();
    expect(find.text('Dùng thư mục này'), findsOneWidget);

    await t.tap(find.text('Dùng thư mục này'));
    await t.pump();

    // Tapping Skip during save must neither pop nor show the skipped message.
    await t.tap(find.text('Bỏ qua'));
    await t.pump();
    expect(find.byType(CloudFolderPickerPage), findsOneWidget);
    expect(find.textContaining('Chưa thêm thư mục nào'), findsNothing);

    // System back during save must also remain blocked.
    await t.binding.handlePopRoute();
    await t.pump();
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
    expect(find.textContaining('Đã thêm “Music” vào Thư viện'), findsOneWidget);
  });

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

  testWidgets('unexpected save failure logs a warning and unlocks retry', (
    t,
  ) async {
    final logs = <LogRecord>[];
    final sub = Logger('cloud.folder_picker').onRecord.listen(logs.add);
    addTearDown(sub.cancel);
    final repo = _FakeRepo((_, _) async => throw StateError('disk full'));
    await start(
      t,
      {},
      extraOverrides: [cloudAccountRepositoryProvider.overrideWithValue(repo)],
    );

    await t.tap(find.text('Dùng thư mục này'));
    await t.pumpAndSettle();

    expect(find.text('Không tải được thư mục này.'), findsOneWidget);
    expect(logs.any((r) => r.level >= Level.WARNING), isTrue);
  });
}
