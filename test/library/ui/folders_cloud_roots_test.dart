import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/ui/folders/cloud_root_status.dart';
import 'package:hilody/src/library/ui/folders/folder_locations.dart';
import 'package:hilody/src/library/ui/folders/folder_tile.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../database/support/test_db.dart';
import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

const _home = StorageVolume(root: '/home/u', kind: StorageVolumeKind.home);

Future<LibraryHarness> _pumpRoots(
  WidgetTester tester, {
  double width = 390,
  String cloudUid = 'dav-1',
  String? cloudRootUrl = 'https://192.168.1.20/remote.php/dav/files/an',
  String folderKey = 'Music/Albums',
  String displayPath = 'Music/Albums',
  CloudSyncStatus status = const CloudSyncStatus(SyncPhase.idle),
  List<Override> extraOverrides = const [],
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/folders',
    width: width,
    height: width > 1000 ? 800 : 844,
    overrides: [
      cloudStatusProvider.overrideWith((ref, uid) => Stream.value(status)),
      ...extraOverrides,
    ],
  );
  final local = await h.addFolder(
    'Music',
    volume: _home,
    root: '/home/u/Music',
  );
  await addLibraryTrack(h.db, source: local.sourceId, locator: 'a.flac');

  final dav = await addSource(
    h.db,
    kind: 'webdav',
    uid: cloudUid,
    name: 'Nextcloud',
    root: cloudRootUrl,
  );
  await addRemoteLibraryFolder(h.db, dav, folderKey, displayPath, 1);
  final prefix = displayPath.isEmpty ? '' : '$displayPath/';
  await addLibraryTrack(
    h.db,
    source: dav,
    locator: '${prefix}Adele/01.flac',
    title: 'One',
  );
  await addLibraryTrack(
    h.db,
    source: dav,
    locator: '${prefix}Adele/02.flac',
    title: 'Two',
  );
  await h.settle(tester);
  return h;
}

KMediaCard _cardTitled(WidgetTester tester, String title) => tester
    .widgetList<KMediaCard>(find.byType(KMediaCard))
    .singleWhere((c) => c.title == title);

void main() {
  group('cloudRootLine', () {
    final l10n = AppLocalizationsEn();
    const counts = '2 songs · 1 folder';

    test('failed and needsLogin replace counts and dim the row', () {
      expect(
        cloudRootLine(l10n, const CloudSyncStatus(SyncPhase.failed), counts),
        (line: l10n.cloudOffline, dimmed: true),
      );
      expect(
        cloudRootLine(
          l10n,
          const CloudSyncStatus(SyncPhase.needsLogin),
          counts,
        ),
        (line: l10n.cloudLogin, dimmed: true),
      );
    });

    test('listing prefixes counts without dimming', () {
      expect(
        cloudRootLine(l10n, const CloudSyncStatus(SyncPhase.listing), counts),
        (line: '${l10n.cloudListing} · $counts', dimmed: false),
      );
    });

    test('other phases and null show plain counts without dimming', () {
      for (final status in <CloudSyncStatus?>[
        null,
        const CloudSyncStatus(SyncPhase.idle),
        const CloudSyncStatus(SyncPhase.checking),
        const CloudSyncStatus(SyncPhase.enriching),
        const CloudSyncStatus(SyncPhase.enrichPaused),
        const CloudSyncStatus(SyncPhase.waitingUnmetered),
        const CloudSyncStatus(SyncPhase.rateLimited),
        const CloudSyncStatus(SyncPhase.noLibraryFolders),
      ]) {
        expect(cloudRootLine(l10n, status, counts), (
          line: counts,
          dimmed: false,
        ), reason: '${status?.phase}');
      }
    });
  });

  group('roots list rows', () {
    testWidgets(
      'mobile cloud root shows cloud tile, account name, and counts',
      (tester) async {
        await _pumpRoots(tester, width: 390);
        final cloud = _cardTitled(tester, 'Albums');
        expect(cloud.line2, 'Nextcloud');
        expect(cloud.line3, '2 songs · 1 folder');
        expect(cloud.dimmed, isFalse);
        expect(
          find.descendant(
            of: find.byType(RootIcon),
            matching: find.byIcon(KIcons.cloud),
          ),
          findsOneWidget,
        );
        final local = _cardTitled(tester, 'Music');
        expect(local.line3, '1 song · 0 folders');
        expect(local.dimmed, isFalse);
        await unmountApp(tester);
      },
    );

    testWidgets('desktop cloud root shows host and path segments on line 2', (
      tester,
    ) async {
      await _pumpRoots(tester, width: 1280);
      final cloud = _cardTitled(tester, 'Albums');
      expect(cloud.line2, '192.168.1.20 › Music › Albums');
      expect(cloud.line3, '2 songs · 1 folder');
      await unmountApp(tester);
    });

    testWidgets(
      'whole-account root shows host on both shells and falls back to account name',
      (tester) async {
        await _pumpRoots(tester, width: 390, folderKey: '', displayPath: '');
        expect(_cardTitled(tester, 'Nextcloud').line2, '192.168.1.20');
        await unmountApp(tester);

        await _pumpRoots(tester, width: 1280, folderKey: '', displayPath: '');
        expect(_cardTitled(tester, 'Nextcloud').line2, '192.168.1.20');
        await unmountApp(tester);

        await _pumpRoots(
          tester,
          width: 390,
          cloudRootUrl: null,
          folderKey: '',
          displayPath: '',
        );
        expect(_cardTitled(tester, 'Nextcloud').line2, 'Nextcloud');
        await unmountApp(tester);
      },
    );

    testWidgets(
      'failed status dims the cloud root with offline text, stays tappable, local unaffected',
      (tester) async {
        final h = await _pumpRoots(
          tester,
          width: 390,
          status: const CloudSyncStatus(SyncPhase.failed),
        );
        final cloud = _cardTitled(tester, 'Albums');
        expect(cloud.line3, AppLocalizationsEn().cloudOffline);
        expect(cloud.dimmed, isTrue);
        expect(cloud.onAction, isNotNull);
        expect(cloud.trailing, isNotNull);
        final local = _cardTitled(tester, 'Music');
        expect(local.line3, '1 song · 0 folders');
        expect(local.dimmed, isFalse);

        await tester.tap(
          find.descendant(
            of: find.byType(FolderTile),
            matching: find.text('Albums'),
          ),
        );
        await h.settle(tester, rounds: 4);
        expect(
          h.location,
          const FolderLocation(sourceUid: 'dav-1', key: 'Music/Albums').path,
        );
        await unmountApp(tester);
      },
    );

    testWidgets('needsLogin dims the cloud root with sign-in text', (
      tester,
    ) async {
      await _pumpRoots(
        tester,
        width: 390,
        status: const CloudSyncStatus(SyncPhase.needsLogin),
      );
      final cloud = _cardTitled(tester, 'Albums');
      expect(cloud.line3, AppLocalizationsEn().cloudLogin);
      expect(cloud.dimmed, isTrue);
      expect(_cardTitled(tester, 'Music').dimmed, isFalse);
      await unmountApp(tester);
    });

    testWidgets('listing prefixes counts without dimming', (tester) async {
      await _pumpRoots(
        tester,
        width: 390,
        status: const CloudSyncStatus(SyncPhase.listing),
      );
      final cloud = _cardTitled(tester, 'Albums');
      expect(
        cloud.line3,
        '${AppLocalizationsEn().cloudListing} · 2 songs · 1 folder',
      );
      expect(cloud.dimmed, isFalse);
      expect(_cardTitled(tester, 'Music').line3, '1 song · 0 folders');
      await unmountApp(tester);
    });

    testWidgets('local roots never watch cloudStatusProvider', (tester) async {
      final h = await pumpLibrary(
        tester,
        initial: '/library/folders',
        width: 390,
        overrides: [
          cloudStatusProvider.overrideWith(
            (ref, uid) => throw StateError('local rows must not watch cloud'),
          ),
        ],
      );
      final a = await h.addFolder(
        'Music',
        volume: _home,
        root: '/home/u/Music',
      );
      final b = await h.addFolder(
        'Other',
        volume: _home,
        root: '/home/u/Other',
      );
      await addLibraryTrack(h.db, source: a.sourceId, locator: 'a.flac');
      await addLibraryTrack(h.db, source: b.sourceId, locator: 'b.flac');
      await h.settle(tester);
      expect(_cardTitled(tester, 'Music').dimmed, isFalse);
      expect(_cardTitled(tester, 'Other').dimmed, isFalse);
      await unmountApp(tester);
    });
  });
}
