import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/ui/menus/more_button.dart';
import 'package:hilody/src/online/ui/cloud/accounts/account_status_band.dart';
import 'package:hilody/src/online/ui/cloud/accounts/library_section.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cloud_kinds.dart';
import 'folder/folder_cloud_test_support.dart';

/// A phone and a wide window.
const _widths = [360.0, 1300.0];

/// WebDAV with every word of a source, or with none.
CloudKind _kind({bool own = true, bool rootIsLibrary = true}) {
  final e = webdavKind.entry;
  return CloudKind(
    CloudSourceEntry(
      source: e.source,
      name: e.name,
      shortName: e.shortName,
      icon: e.icon,
      hint: e.hint,
      emptyText: e.emptyText,
      accountPage: e.accountPage,
      rootIsLibrary: rootIsLibrary,
      folderRow: own
          ? (_, key, name) =>
                (icon: KIcons.bot, title: 'Kênh $name', detail: 'Loại của $key')
          : null,
      folderRemoveTexts: own
          ? (_, key) => const CloudFolderRemoveTexts(
              hint: 'Kênh không đổi',
              detail: 'Bot vẫn ở trong đó',
              body: 'Bài ở đây rời Thư viện',
              confirm: 'Bỏ kênh',
            )
          : null,
      libraryEmptyText: own ? (_) => 'Chưa có kênh nào' : null,
      needsLoginText: own ? (_) => 'Dán lại mã của bot' : null,
      unreachableText: own ? (_) => 'Kiểm tra mạng của máy này' : null,
      folderInserts: own
          ? (_, {required uid, required folderId}) => null
          : null,
    ),
  );
}

FakeFolderBrowse _browse({int songs = 0, bool down = false}) =>
    FakeFolderBrowse(
      supportsServerSearch: true,
      onLevel: (folderId, _, _) async => down
          ? const Err(SourceError(SourceErrorKind.unreachable))
          : Ok(
              FolderBrowsePage(
                folders: [
                  if (folderId == null)
                    const CloudFolder(id: 'Pop', name: 'Pop', fileCount: 84),
                ],
                files: [
                  for (var i = 0; i < songs; i++)
                    webDavFile('dav-1', 'Song $i.flac'),
                ],
              ),
            ),
      onSearch: (_, _, _) async => Ok(
        FolderBrowsePage(
          folders: const [CloudFolder(id: 'Pop', name: 'Pop', fileCount: 84)],
          files: const [],
        ),
      ),
    );

Future<FolderCloudEnv> _page(
  WidgetTester tester,
  CloudKind kind, {
  double width = 360,
  List<String> libraryKeys = const ['Pop'],
  int songs = 0,
  bool down = false,
  Map<String, CloudSyncStatus> statuses = const {},
}) => pumpFolderCloudPage(
  tester,
  width: width,
  textScale: 2,
  kind: kind,
  adapters: {'dav-1': _browse(songs: songs, down: down)},
  accounts: [(uid: 'dav-1', name: 'Nhà', libraryKeys: libraryKeys)],
  statuses: statuses,
);

/// A part of the account page on its own, at 200 % text.
Future<void> _part(
  WidgetTester tester,
  FolderCloudEnv env,
  Widget Function(CloudAccountView account) part,
) async {
  final account = env.container.read(cloudAccountsProvider).value!.single;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: env.container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: const Locale('vi'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(body: ListView(children: [part(account)])),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void _expectOwn(bool own, String mine, String common) {
  expect(find.textContaining(mine), own ? findsOneWidget : findsNothing);
  expect(find.textContaining(common), own ? findsNothing : findsOneWidget);
}

void main() {
  for (final width in _widths) {
    for (final own in [true, false]) {
      final what = 'own $own, width $width';

      testWidgets('an empty Library on the account page: $what', (
        tester,
      ) async {
        final kind = _kind(own: own);
        final env = await _page(tester, kind, width: width, libraryKeys: []);
        await _part(
          tester,
          env,
          (account) => CloudLibrarySection(
            account: account,
            kind: kind,
            status: const CloudSyncStatus(SyncPhase.idle),
            busy: false,
          ),
        );
        _expectOwn(own, 'Chưa có kênh nào', 'Chưa có thư mục nào');
        expect(tester.takeException(), isNull);
      });

      testWidgets('a folder on the root page, its menu and its question: '
          '$what', (tester) async {
        await _page(tester, _kind(own: own), width: width);
        _expectRow(own);
        expect(
          find.text('Đã trong Thư viện'),
          own ? findsNothing : findsOneWidget,
        );

        await _tap(tester, find.byType(LibraryMoreButton));
        // The row under the sheet and the head of the sheet.
        expect(
          find.text('Loại của Pop'),
          own ? findsNWidgets(2) : findsNothing,
        );
        expect(find.byIcon(KIcons.bot), own ? findsNWidgets(2) : findsNothing);
        await _tap(tester, find.text('Bỏ khỏi thư viện'));
        _expectOwn(own, 'Bài ở đây rời Thư viện', 'Bài trong thư mục này');
        _expectOwn(own, 'Bot vẫn ở trong đó', 'Tệp trên Nhà');
        _expectOwn(own, 'Bỏ kênh', 'Bỏ thư mục');
        await _tap(tester, find.text('Huỷ'));
        expect(tester.takeException(), isNull);
      });

      testWidgets('the question on the account page: $what', (tester) async {
        final kind = _kind(own: own);
        final env = await _page(tester, kind, width: width);
        await _part(
          tester,
          env,
          (account) => CloudLibrarySection(
            account: account,
            kind: kind,
            status: const CloudSyncStatus(SyncPhase.idle),
            busy: false,
          ),
        );
        await _tap(tester, find.byIcon(KIcons.close));
        _expectOwn(own, 'Bài ở đây rời Thư viện', 'Bài trong thư mục này');
        _expectOwn(own, 'Bỏ kênh', 'Bỏ thư mục');
        await _tap(tester, find.text('Huỷ'));
        expect(tester.takeException(), isNull);
      });

      testWidgets('a folder in the search results: $what', (tester) async {
        await _page(tester, _kind(own: own), width: width);
        await tester.enterText(find.byType(TextField), 'pop');
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        _expectRow(own);
        expect(find.text('Nhà › /'), own ? findsNothing : findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the page of an account to sign in again: $what', (
        tester,
      ) async {
        await _page(
          tester,
          _kind(own: own),
          width: width,
          statuses: {'dav-1': const CloudSyncStatus(SyncPhase.needsLogin)},
        );
        _expectOwn(own, 'Dán lại mã của bot', 'Server từ chối');
        expect(tester.takeException(), isNull);
      });

      testWidgets('the notice on the account page to sign in again: $what', (
        tester,
      ) async {
        final env = await _page(tester, _kind(own: own), width: width);
        await _part(
          tester,
          env,
          (account) => AccountStatusBand(
            account: account,
            status: const CloudSyncStatus(SyncPhase.needsLogin),
          ),
        );
        _expectOwn(own, 'Dán lại mã của bot', 'Server từ chối');
        expect(tester.takeException(), isNull);
      });

      testWidgets('the page and the notice of a lost connection: $what', (
        tester,
      ) async {
        const lost = CloudSyncStatus(SyncPhase.failed);
        final env = await _page(
          tester,
          _kind(own: own),
          width: width,
          down: true,
          statuses: {'dav-1': lost},
        );
        _expectOwn(own, 'Kiểm tra mạng của máy này', 'Kiểm tra server');
        await _part(
          tester,
          env,
          (account) => AccountStatusBand(account: account, status: lost),
        );
        _expectOwn(own, 'Kiểm tra mạng của máy này', 'Kiểm tra server');
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'songs keep a fixed extent where the source has no rows: $what',
        (tester) async {
          await _page(tester, _kind(own: own), width: width, songs: 3);
          expect(find.byType(SliverFixedExtentList), findsNWidgets(2));
          expect(find.byType(SliverList), findsNothing);
        },
      );
    }
  }

  testWidgets('a source that has not answered is named', (tester) async {
    const late = CloudSyncStatus(
      SyncPhase.failed,
      error: SourceError(SourceErrorKind.timeout),
    );
    final env = await _page(
      tester,
      _kind(),
      down: true,
      statuses: {'dav-1': late},
    );
    void expectNoAnswer() {
      expect(find.textContaining('WebDAV chưa trả lời.'), findsOneWidget);
      expect(find.textContaining('App sẽ tự thử lại.'), findsOneWidget);
      expect(find.textContaining('Kiểm tra mạng'), findsNothing);
    }

    expectNoAnswer();
    await _part(
      tester,
      env,
      (account) => AccountStatusBand(account: account, status: late),
    );
    expectNoAnswer();
  });

  testWidgets('outside the Library a described folder still says it is in it', (
    tester,
  ) async {
    await _page(tester, _kind(rootIsLibrary: false));
    expect(find.text('84 bài · Đã trong Thư viện'), findsOneWidget);
  });
}

/// The row of the one folder: the source's words or the app's.
void _expectRow(bool own) {
  expect(find.text('Kênh Pop'), own ? findsOneWidget : findsNothing);
  expect(find.text('Loại của Pop'), own ? findsOneWidget : findsNothing);
  expect(find.byIcon(KIcons.bot), own ? findsOneWidget : findsNothing);
  expect(find.text('84 bài'), own ? findsOneWidget : findsNothing);
  if (!own) expect(find.text('Pop'), findsWidgets);
}
