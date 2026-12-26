import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/online/ui/cloud/accounts/account_list_page.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../screens/first_run/support/first_run_host.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/memory_settings_store.dart';

void main() {
  testWidgets(
    'account list distinguishes loading, error and empty, then orders recent accounts',
    (t) async {
      final stream = StreamController<List<CloudAccountView>>.broadcast();
      addTearDown(stream.close);
      final settings = MemorySettingsStore();
      await settings.write('app.language', 'vi');
      await settings.write('cloud.accounts', {
        'used': {'B': 100},
        'view': <String, String>{},
      });
      await pumpFirstRun(
        t,
        android: true,
        settings: settings,
        settle: false,
        child: Scaffold(body: CloudAccountListPage(kind: subsonicKind)),
        overrides: [
          extensionRegistryProvider.overrideWithValue(testCloudRegistry),
          cloudAccountsProvider.overrideWith((_) => stream.stream),
          cloudStatusProvider.overrideWith(
            (_, uid) => Stream.value(
              CloudSyncStatus(
                uid == 'A' ? SyncPhase.failed : SyncPhase.rateLimited,
              ),
            ),
          ),
        ],
      );
      await t.pump();
      expect(
        t.widget<KProgressBar>(find.byType(KProgressBar)).semanticLabel,
        'Đang tải…',
      );
      expect(find.text('Chưa có tài khoản Subsonic.'), findsNothing);
      stream.addError(StateError('unavailable'));
      await t.pump();
      await t.pump();
      expect(find.text('Thử lại'), findsOneWidget);
      await t.tap(find.text('Thử lại'));
      await t.pump();
      await t.pump();
      stream.add([]);
      await t.pumpAndSettle();
      expect(find.text('Chưa có tài khoản Subsonic.'), findsOneWidget);
      stream.add([
        for (final name in ['A', 'B', 'C'])
          (
            uid: name,
            kind: name == 'C' ? 'webdav' : 'subsonic',
            name: name,
            root: 'https://$name',
            account: 'u',
            addedAt: 0,
            lastScanAt: null,
          ),
      ]);
      await t.pumpAndSettle();
      expect(find.text('2 tài khoản'), findsOneWidget);
      expect(
        t
            .widgetList<SetupRowFrame>(find.byType(SetupRowFrame))
            .map((r) => (r.title as Text).data),
        ['B', 'A'],
      );
      expect(find.text('Không kết nối được'), findsOneWidget);
      expect(find.text('Kết nối được'), findsOneWidget);
      expect(find.textContaining('Server bận'), findsNothing);
    },
  );

  testWidgets(
    'WebDAV account row prefers live visible count and keeps enrich progress separate',
    (t) async {
      final countStream = StreamController<int>.broadcast();
      final statusStream = StreamController<CloudSyncStatus>.broadcast();
      addTearDown(countStream.close);
      addTearDown(statusStream.close);
      final settings = MemorySettingsStore();
      await settings.write('app.language', 'vi');
      final syncedAt = DateTime.now().millisecondsSinceEpoch;
      await pumpFirstRun(
        t,
        android: true,
        settings: settings,
        settle: false,
        child: Scaffold(body: CloudAccountListPage(kind: webdavKind)),
        overrides: [
          extensionRegistryProvider.overrideWithValue(testCloudRegistry),
          cloudAccountsProvider.overrideWith(
            (_) => Stream.value([
              (
                uid: 'dav-1',
                kind: 'webdav',
                name: 'NAS',
                root: 'https://nas.local/dav',
                account: 'u',
                addedAt: 0,
                lastScanAt: syncedAt,
              ),
            ]),
          ),
          cloudStatusProvider.overrideWith((_, _) => statusStream.stream),
          cloudSongCountProvider.overrideWith((_, _) => countStream.stream),
        ],
      );
      await t.pumpAndSettle();
      statusStream.add(
        CloudSyncStatus(SyncPhase.idle, count: 99, lastSyncAt: syncedAt),
      );
      countStream.add(12);
      await t.pumpAndSettle();
      expect(find.textContaining('12 bài'), findsOneWidget);
      expect(find.textContaining('99 bài'), findsNothing);

      countStream.add(15);
      await t.pump();
      await t.pump();
      expect(find.textContaining('15 bài'), findsOneWidget);

      statusStream.add(
        const CloudSyncStatus(SyncPhase.enriching, done: 4, pending: 5),
      );
      await t.pump();
      await t.pump();
      expect(find.text('Đang đọc tag · 4 / 9'), findsOneWidget);
    },
  );

  for (final scans in [true, false]) {
    testWidgets('an account of a third source, scans $scans', (t) async {
      final registry = thirdCloudRegistry(scans: scans);
      final syncedAt = DateTime.now().millisecondsSinceEpoch;
      await pumpFirstRun(
        t,
        android: true,
        settings: MemorySettingsStore()..write('app.language', 'vi'),
        child: Scaffold(
          body: CloudAccountListPage(
            kind: cloudKindOf(registry, 'fake-cloud')!,
          ),
        ),
        overrides: [
          extensionRegistryProvider.overrideWithValue(registry),
          cloudAccountsProvider.overrideWith(
            (_) => Stream.value([
              (
                uid: 't',
                kind: 'fake-cloud',
                name: 'Home',
                root: '',
                account: 'u',
                addedAt: 0,
                lastScanAt: syncedAt,
              ),
            ]),
          ),
          cloudStatusProvider.overrideWith(
            (_, _) => Stream.value(const CloudSyncStatus(SyncPhase.idle)),
          ),
          cloudSongCountProvider.overrideWith((_, _) => Stream.value(2418)),
        ],
      );
      expect(
        find.textContaining('2.418 bài'),
        scans ? findsOneWidget : findsNothing,
      );
      expect(find.text('Kết nối được'), scans ? findsNothing : findsOneWidget);
    });
  }

  testWidgets('the back button lines up with the content', (t) async {
    final settings = MemorySettingsStore();
    await settings.write('app.language', 'vi');
    await pumpFirstRun(
      t,
      android: false,
      settings: settings,
      child: Scaffold(body: CloudAccountListPage(kind: subsonicKind)),
      overrides: [
        extensionRegistryProvider.overrideWithValue(testCloudRegistry),
        cloudAccountsProvider.overrideWith((_) => Stream.value([])),
      ],
    );
    for (final width in [1280.0, 400.0]) {
      t.view.physicalSize = Size(width, 800);
      t.view.devicePixelRatio = 1;
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.byType(PageHeader)).dx,
        t.getTopLeft(find.byType(KDetailTitle)).dx,
        reason: 'width $width',
      );
    }
    t.view.reset();
  });
}
