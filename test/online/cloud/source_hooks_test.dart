import 'dart:async';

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
import 'package:hilody/src/platform/state/network_cost_provider.dart'
    show mobileDataDeviceProvider;
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cloud_kinds.dart';
import '../../support/cloud_lock.dart';
import '../../support/test_cloud_connections.dart';
import 'folder/folder_cloud_test_support.dart';

/// A phone and a wide window.
const _widths = [360.0, 1300.0];

/// WebDAV with every hook of a source, or with none.
CloudKind _kind({bool own = true, bool row = true}) {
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
      rescanTexts: own
          ? (_) => (detail: 'Đọc lại mọi kênh', notice: 'Sẽ đi lại từ đầu')
          : null,
      // Off on the root page here: source_words_test.dart holds those rows.
      folderRow: own && row
          ? (_, key, name) =>
                (icon: KIcons.bot, title: 'Kênh $name', detail: 'Loại của $key')
          : null,
      folderRemoveTexts: own
          ? (_, key) => CloudFolderRemoveTexts(
              hint: 'Kênh không đổi',
              detail: 'Còn ở máy chủ: $key',
            )
          : null,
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
  FakeFolderBrowse? browse,
  bool mobileData = false,
}) {
  final lock = ValueNotifier(locked);
  addTearDown(lock.dispose);
  return pumpFolderCloudPage(
    tester,
    width: width,
    textScale: 2,
    kind: _kind(own: own, row: false),
    adapters: {'dav-1': browse ?? _browse(folders)},
    accounts: [
      if (account) (uid: 'dav-1', name: 'Nhà', libraryKeys: libraryKeys),
    ],
    extraOverrides: [
      cloudLockOverride(lock),
      if (mobileData) ...[
        mobileDataDeviceProvider.overrideWithValue(true),
        cloudServicesProvider.overrideWithValue((
          connections: testCloudConnections(
            (_, _) => throw UnsupportedError('No connection'),
          ),
          decode: (_, _) => throw UnsupportedError('No tags'),
          saveCover: (_) => throw UnsupportedError('No covers'),
          metered: () => true,
        )),
      ],
    ],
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
        await _page(
          tester,
          ['Albums'],
          own: own,
          width: width,
          libraryKeys: ['Albums'],
        );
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
        expect(
          find.text('Kênh không đổi'),
          own ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Tệp trên server không bị xoá'),
          own ? findsNothing : findsOneWidget,
        );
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

        expect(find.text('Kênh Albums'), own ? findsOneWidget : findsNothing);
        expect(
          find.text('Loại của Albums'),
          own ? findsOneWidget : findsNothing,
        );
        expect(find.byIcon(KIcons.bot), own ? findsOneWidget : findsNothing);
        expect(find.text('Nhà › Albums'), own ? findsNothing : findsOneWidget);
        expect(
          find.text('Đọc lại mọi kênh'),
          own ? findsOneWidget : findsNothing,
        );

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

  Future<void> add(FolderCloudEnv env, String key) =>
      addRemoteLibraryFolder(env.db, env.sourceIds['dav-1']!, key, key, 3000);

  group('a root that lists the Library', () {
    testWidgets('drops a removed folder the source still lists, unasked', (
      tester,
    ) async {
      final browse = _browse(['Albums', 'Live']);
      final env = await _page(
        tester,
        [],
        own: true,
        browse: browse,
        libraryKeys: ['Albums', 'Live'],
      );
      expect(browse.levelCalls, hasLength(1));

      await env.repo.removeLibraryFolder('dav-1', 'Albums');
      await tester.pumpAndSettle();
      expect(find.text('Albums'), findsNothing);
      expect(find.text('Live'), findsOneWidget);
      expect(browse.levelCalls, hasLength(1));

      await env.repo.removeLibraryFolder('dav-1', 'Live');
      await tester.pumpAndSettle();
      expect(find.text('Sẵn sàng dav-1'), findsOneWidget);
      expect(browse.levelCalls, hasLength(1));
    });

    testWidgets('folders added in a row take one more read', (tester) async {
      final folders = ['Albums'];
      final gates = <Completer<void>>[];
      var hold = false;
      final browse = FakeFolderBrowse(
        onLevel: (_, _, _) async {
          final now = [...folders];
          if (hold) await (gates..add(Completer())).last.future;
          return Ok(
            FolderBrowsePage(
              folders: [for (final n in now) CloudFolder(id: n, name: n)],
              files: const [],
            ),
          );
        },
      );
      final env = await _page(
        tester,
        [],
        own: true,
        browse: browse,
        libraryKeys: ['Albums'],
      );
      hold = true;
      for (var i = 0; i < 6; i++) {
        folders.add('Kênh $i');
        await add(env, 'Kênh $i');
        for (var p = 0; p < 5; p++) {
          await tester.pump(const Duration(milliseconds: 10));
        }
      }
      expect(gates, hasLength(1));
      hold = false;
      gates.single.complete();
      await tester.pumpAndSettle();
      expect(browse.levelCalls, hasLength(3));
      expect(find.text('Kênh 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows on Back a folder added from below it', (tester) async {
      final folders = ['Albums'];
      final env = await _page(
        tester,
        folders,
        own: true,
        libraryKeys: ['Albums'],
      );
      await _tap(tester, find.text('Albums'));
      folders.add('Live');
      await add(env, 'Live');
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Live'), findsOneWidget);
    });

    testWidgets('shows a folder added on a page above it, read once', (
      tester,
    ) async {
      final folders = ['Albums'];
      final browse = _browse(folders);
      final env = await _page(
        tester,
        folders,
        own: true,
        browse: browse,
        libraryKeys: ['Albums'],
      );
      unawaited(env.router.push('/online/cloud/webdav/accounts'));
      await tester.pumpAndSettle();
      for (final name in ['Live', 'Remix']) {
        folders.add(name);
        await add(env, name);
        await tester.pumpAndSettle();
      }
      env.router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Live'), findsOneWidget);
      expect(find.text('Remix'), findsOneWidget);
      expect(browse.levelCalls.length, lessThanOrEqualTo(3));
    });

    testWidgets('is not read over and over for a folder it never lists', (
      tester,
    ) async {
      final browse = _browse(['Albums']);
      final env = await _page(
        tester,
        [],
        own: true,
        browse: browse,
        libraryKeys: ['Albums'],
      );
      await add(env, 'Unknown');
      await tester.pumpAndSettle();
      expect(browse.levelCalls, hasLength(2));
      await _tap(tester, find.text('Albums'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      // Albums itself, and nothing for the root.
      expect(browse.levelCalls, hasLength(3));
    });

    testWidgets('is not read once the page is closed', (tester) async {
      final browse = _browse(['Albums']);
      final env = await _page(tester, [], own: true, browse: browse);
      final reads = browse.levelCalls.length;
      await tester.pumpWidget(const SizedBox.shrink());
      await add(env, 'Live');
      await tester.pumpAndSettle();
      expect(browse.levelCalls, hasLength(reads));
      expect(tester.takeException(), isNull);
    });
  });

  group('the question before a rescan', () {
    final row = find.text('Quét lại toàn bộ');
    final notice = find.textContaining('Sẽ đi lại từ đầu');

    Future<FolderCloudEnv> open(
      WidgetTester tester, {
      bool mobileData = false,
    }) async {
      final env = await _page(tester, [], own: true, mobileData: mobileData);
      await _parts(tester, env, _kind(), 360);
      return env;
    }

    for (final mobileData in [false, true]) {
      testWidgets('starts nothing on Back, and the row works again, '
          'mobile data $mobileData', (tester) async {
        final env = await open(tester, mobileData: mobileData);
        await _tap(tester, row);
        expect(notice, findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(notice, findsNothing);
        expect(env.sync.fullRescans, isEmpty);
        await _tap(tester, row);
        await _tap(tester, find.text('Quét ngay'));
        expect(env.sync.fullRescans, ['dav-1']);
      });

      testWidgets('starts nothing when its page goes away under it, '
          'mobile data $mobileData', (tester) async {
        final env = await open(tester, mobileData: mobileData);
        await _tap(tester, row);
        final dialog = tester.element(find.byType(AlertDialog));
        Navigator.of(dialog).removeRouteBelow(ModalRoute.of(dialog)!);
        await tester.pumpAndSettle();
        expect(find.byType(RescanActions, skipOffstage: false), findsNothing);
        await tester.tap(find.text('Quét ngay'));
        await tester.pumpAndSettle();
        expect(env.sync.fullRescans, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    for (final (button, metered) in [
      ('Chờ Wi-Fi', false),
      ('Quét ngay', true),
    ]) {
      testWidgets('is one with the mobile data one: $button', (tester) async {
        final env = await open(tester, mobileData: true);
        await _tap(tester, row);
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(notice, findsOneWidget);
        expect(find.textContaining('Hilody liệt kê lại'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(env.sync.fullRescans, isEmpty);

        await _tap(tester, row);
        await _tap(tester, find.text(button));
        expect(find.byType(AlertDialog), findsNothing);
        expect(env.sync.fullRescans, ['dav-1']);
        expect(env.sync.meteredRescans, [if (metered) 'dav-1']);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
