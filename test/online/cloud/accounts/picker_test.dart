import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:kanaru/src/online/ui/cloud/cloud_folder_picker_page.dart';
import 'package:kanaru/src/storage/domain/cloud/cloud_folder.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/cloud/fixture.dart';
import '../../../screens/first_run/support/first_run_host.dart';
import '../../../support/memory_settings_store.dart';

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
  }) async {
    return pumpFirstRun(
      t,
      android: mobile,
      height: 900,
      settle: settle,
      settings: MemorySettingsStore()..write('app.language', 'vi'),
      child: const Scaffold(
        body: CloudFolderPickerPage(uid: 'uid', afterAdd: true),
      ),
      overrides: [
        cloudAccountsProvider.overrideWith(
          (_) => Stream.value([
            (
              uid: 'uid',
              kind: 'webdav',
              name: 'Nextcloud',
              root: 'https://host',
              account: 'a',
              addedAt: 1,
              lastScanAt: null,
            ),
          ]),
        ),
        cloudStorageProvider.overrideWith((_, _) => server),
        cloudFoldersProvider.overrideWith((_, _) => Stream.value(keys)),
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
}
