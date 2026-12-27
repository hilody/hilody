import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/ui/menus/more_button.dart';
import 'package:hilody/src/online/ui/cloud/accounts/library_section.dart';
import 'package:hilody/src/online/ui/cloud/accounts/rescan_actions.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cloud_kinds.dart';
import '../../support/cloud_lock.dart';
import 'folder/folder_cloud_test_support.dart';

/// A phone and a wide window.
const _widths = [360.0, 1300.0];

/// WebDAV with every hook of a source, or with none.
CloudKind _kind({bool own = true}) {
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
      lockedText: own
          ? (_, {required hasAccount}) => 'Khoá của nguồn $hasAccount'
          : null,
      rescanNotice: own ? (_) => 'Sẽ đi lại từ đầu' : null,
      folderRemoveText: own ? (_, key) => 'Còn ở máy chủ: $key' : null,
      libraryAddRows: own
          ? (_, _, uid) => [
              SetupAddRow(
                icon: KIcons.add,
                label: Text('Thêm kênh $uid'),
                onTap: () {},
              ),
            ]
          : null,
      rootTop: own ? (_, uid) => Text('Chưa nối $uid') : null,
      rootEmpty: own ? (_, uid) => Center(child: Text('Sẵn sàng $uid')) : null,
      rootIsLibrary: own,
    ),
  );
}

/// The server's root lists [folders], as it is at each request.
FakeFolderBrowse _browse(List<String> folders) => FakeFolderBrowse(
  onLevel: (_, _, _) async => Ok(
    FolderBrowsePage(
      folders: [for (final name in folders) CloudFolder(id: name, name: name)],
      files: const [],
    ),
  ),
);

Future<FolderCloudEnv> _page(
  WidgetTester tester,
  List<String> folders, {
  required bool own,
  double width = 360,
  List<String> libraryKeys = const [],
  bool account = true,
  bool locked = false,
}) {
  final lock = ValueNotifier(locked);
  addTearDown(lock.dispose);
  return pumpFolderCloudPage(
    tester,
    width: width,
    textScale: 2,
    kind: _kind(own: own),
    adapters: {'dav-1': _browse(folders)},
    accounts: [
      if (account) (uid: 'dav-1', name: 'Nhà', libraryKeys: libraryKeys),
    ],
    extraOverrides: [cloudLockOverride(lock)],
  );
}

/// The two parts of an account page that a source may take, on their own.
Future<void> _parts(
  WidgetTester tester,
  FolderCloudEnv env,
  CloudKind kind,
  double width,
) async {
  final account = env.container.read(cloudAccountsProvider).value!.single;
  const status = CloudSyncStatus(SyncPhase.idle);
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
        home: Scaffold(
          body: ListView(
            children: [
              CloudLibrarySection(
                account: account,
                kind: kind,
                status: status,
                busy: false,
              ),
              RescanActions(account: account, status: status, busy: false),
            ],
          ),
        ),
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

void main() {
  for (final width in _widths) {
    for (final own in [true, false]) {
      final what = 'own $own, width $width';

      testWidgets('empty root, then a folder joins the Library: $what', (
        tester,
      ) async {
        final folders = <String>[];
        final env = await _page(tester, folders, own: own, width: width);
        expect(
          find.text('Sẵn sàng dav-1'),
          own ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Thư mục này trống.'),
          own ? findsNothing : findsOneWidget,
        );
        expect(find.text('Chưa nối dav-1'), findsNothing);

        folders.add('Albums');
        await addRemoteLibraryFolder(
          env.db,
          env.sourceIds['dav-1']!,
          'Albums',
          'Albums',
          3000,
        );
        await tester.pumpAndSettle();
        // Only a source whose root is the Library reads it again.
        expect(find.text('Albums'), own ? findsOneWidget : findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a row above the folders: $what', (tester) async {
        await _page(tester, ['Albums'], own: own, width: width);
        final top = find.text('Chưa nối dav-1');
        expect(top, own ? findsOneWidget : findsNothing);
        if (own) {
          expect(
            tester.getTopLeft(top).dy,
            lessThan(tester.getTopLeft(find.text('Albums')).dy),
          );
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('the remove question of a folder: $what', (tester) async {
        final env = await _page(
          tester,
          ['Albums'],
          own: own,
          width: width,
          libraryKeys: ['Albums'],
        );
        await _tap(tester, find.byType(LibraryMoreButton));
        await _tap(tester, find.text('Bỏ khỏi thư viện'));
        expect(
          find.text('Còn ở máy chủ: Albums'),
          own ? findsOneWidget : findsNothing,
        );
        expect(
          find.textContaining('Tệp trên Nhà'),
          own ? findsNothing : findsWidgets,
        );
        await _tap(tester, find.text('Huỷ'));
        expect(await env.liveFolderKeys('dav-1'), ['Albums']);
        expect(tester.takeException(), isNull);
      });

      testWidgets('add rows, remove question, rescan: $what', (tester) async {
        final env = await _page(
          tester,
          ['Albums'],
          own: own,
          width: width,
          libraryKeys: ['Albums'],
        );
        await _parts(tester, env, _kind(own: own), width);
        expect(
          find.text('Thêm kênh dav-1'),
          own ? findsOneWidget : findsNothing,
        );
        expect(find.text('Thêm thư mục'), own ? findsNothing : findsOneWidget);

        await _tap(tester, find.byIcon(KIcons.close));
        expect(
          find.text('Còn ở máy chủ: Albums'),
          own ? findsOneWidget : findsNothing,
        );
        await _tap(tester, find.text('Huỷ'));

        // The registry of the page holds the kind of [_page].
        await _tap(tester, find.text('Quét lại toàn bộ'));
        if (own) {
          expect(find.text('Sẽ đi lại từ đầu'), findsOneWidget);
          expect(env.sync.fullRescans, isEmpty);
          await _tap(tester, find.text('Huỷ'));
          expect(env.sync.fullRescans, isEmpty);
          await _tap(tester, find.text('Quét lại toàn bộ'));
          await _tap(tester, find.text('Quét ngay'));
        }
        expect(find.text('Sẽ đi lại từ đầu'), findsNothing);
        expect(env.sync.fullRescans, ['dav-1']);
        expect(tester.takeException(), isNull);
      });

      for (final account in [true, false]) {
        testWidgets('locked page, account $account: $what', (tester) async {
          await _page(
            tester,
            [],
            own: own,
            width: width,
            account: account,
            locked: true,
          );
          expect(
            find.text('Khoá của nguồn $account'),
            own ? findsOneWidget : findsNothing,
          );
          expect(find.textContaining('cần Hilody Pro'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
