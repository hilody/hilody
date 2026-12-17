import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_search_controller.dart';
import 'package:hilody/src/storage/domain/cloud/browse/browse_page.dart';
import 'package:hilody/src/storage/domain/cloud/cloud_folder.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import 'folder_cloud_test_support.dart';

void main() {
  testWidgets(
    'folder menu Add merges child library folders silently and Undo restores the exact merged children',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => switch (folderId) {
          null => const Ok(
            FolderBrowsePage(
              folders: [
                CloudFolder(
                  id: 'Music',
                  name: 'Music',
                  folderCount: 2,
                  fileCount: 0,
                ),
              ],
              files: [],
            ),
          ),
          'Music' => const Ok(
            FolderBrowsePage(
              folders: [
                CloudFolder(id: 'Music/Pop', name: 'Pop'),
                CloudFolder(id: 'Music/Rock', name: 'Rock'),
              ],
              files: [],
            ),
          ),
          _ => const Ok(FolderBrowsePage(folders: [], files: [])),
        },
      );
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
        accounts: [
          (
            uid: 'dav-1',
            name: 'Nextcloud',
            libraryKeys: const ['Music/Pop', 'Music/Rock'],
          ),
        ],
      );

      expect(await env.liveFolderKeys('dav-1'), ['Music/Pop', 'Music/Rock']);
      expect(find.text('Đã trong Thư viện'), findsNothing);

      // Open ⋮ menu on parent folder "Music".
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();

      expect(find.text('Nextcloud'), findsWidgets);
      expect(find.text('2 thư mục'), findsWidgets);
      expect(find.text('Thêm vào thư viện'), findsOneWidget);
      expect(find.text('Quét thư mục này và mọi thư mục con'), findsOneWidget);

      // Tap Add: merges children silently into "Music" and offers Undo.
      await tester.tap(find.text('Thêm vào thư viện'));
      await tester.pumpAndSettle();

      expect(await env.liveFolderKeys('dav-1'), ['Music']);
      expect(find.text('Đã trong Thư viện'), findsOneWidget);
      expect(
        find.text('Đã thêm “Music” vào Thư viện · đang quét'),
        findsOneWidget,
      );
      expect(find.text('Hoàn tác'), findsOneWidget);

      // Tap Undo: restores exactly the two previously merged child folders.
      await tester.tap(find.text('Hoàn tác'));
      await tester.pumpAndSettle();

      expect(await env.liveFolderKeys('dav-1'), ['Music/Pop', 'Music/Rock']);
      expect(find.text('Đã trong Thư viện'), findsNothing);

      // Entering Music shows both restored children still in library.
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      expect(find.text('Đã trong Thư viện'), findsNWidgets(2));
    },
  );

  testWidgets(
    'folder menu Remove shows confirmation dialog with retained-favorites wording and removes on confirm',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'Albums', name: 'Albums')],
            files: [],
          ),
        ),
      );
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
        accounts: [
          (uid: 'dav-1', name: 'Nextcloud', libraryKeys: const ['Albums']),
        ],
      );

      expect(find.text('Đã trong Thư viện'), findsOneWidget);

      // Open ⋮ menu and tap "Bỏ khỏi thư viện".
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      expect(find.text('Bỏ khỏi thư viện'), findsOneWidget);
      expect(find.text('Tệp trên server không bị xoá'), findsOneWidget);

      await tester.tap(find.text('Bỏ khỏi thư viện'));
      await tester.pumpAndSettle();

      // Verify exact confirmation dialog wording.
      expect(find.text('Bỏ “Albums” khỏi Thư viện?'), findsOneWidget);
      expect(
        find.text(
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

      // Cancel keeps the folder in library.
      await tester.tap(find.text('Huỷ'));
      await tester.pumpAndSettle();
      expect(await env.liveFolderKeys('dav-1'), ['Albums']);

      // Re-open and confirm removal.
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bỏ khỏi thư viện'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bỏ thư mục'));
      await tester.pumpAndSettle();

      expect(await env.liveFolderKeys('dav-1'), isEmpty);
      expect(find.text('Đã trong Thư viện'), findsNothing);
      expect(find.text('Đã bỏ “Albums” khỏi Thư viện'), findsOneWidget);
    },
  );

  testWidgets(
    'folder covered by an ancestor or whole account shows disabled menu item and right-click works on desktop',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => switch (folderId) {
          null => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'Albums', name: 'Albums')],
              files: [],
            ),
          ),
          'Albums' => const Ok(
            FolderBrowsePage(
              folders: [
                CloudFolder(id: 'Albums/After Hours', name: 'After Hours'),
              ],
              files: [],
            ),
          ),
          _ => const Ok(FolderBrowsePage(folders: [], files: [])),
        },
      );
      final env = await pumpFolderCloudPage(
        tester,
        width: 1300,
        adapters: {'dav-1': browse},
        accounts: [
          (uid: 'dav-1', name: 'Nextcloud', libraryKeys: const ['Albums']),
        ],
      );

      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();
      expect(find.text('Đã trong Thư viện (từ Albums)'), findsOneWidget);

      // Right-click on desktop opens the same folder menu.
      final center = tester.getCenter(find.text('After Hours'));
      final gesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('Thêm vào thư viện'), findsOneWidget);
      expect(
        tester.getSemantics(
          find
              .ancestor(
                of: find.text('Thêm vào thư viện'),
                matching: find.byType(Semantics),
              )
              .first,
        ),
        isSemantics(hasEnabledState: true, isEnabled: false),
      );
      expect(find.text('Đã trong Thư viện (từ Albums)'), findsNWidgets(2));

      // Tapping the disabled item does nothing.
      await tester.tap(find.text('Thêm vào thư viện'));
      await tester.pumpAndSettle();
      expect(await env.liveFolderKeys('dav-1'), ['Albums']);
    },
  );

  testWidgets(
    'whole account in library shows dimmed whole-account coverage in folder menu',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'Music', name: 'Music')],
            files: [],
          ),
        ),
      );
      await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
        accounts: [
          (uid: 'dav-1', name: 'Synology', libraryKeys: const ['']),
        ],
      );

      expect(find.text('Đã trong Thư viện (cả tài khoản)'), findsOneWidget);
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();

      expect(find.text('Thêm vào thư viện'), findsOneWidget);
      expect(
        tester.getSemantics(
          find
              .ancestor(
                of: find.text('Thêm vào thư viện'),
                matching: find.byType(Semantics),
              )
              .first,
        ),
        isSemantics(hasEnabledState: true, isEnabled: false),
      );
      expect(find.text('Đã trong Thư viện (cả tài khoản)'), findsNWidgets(2));
    },
  );

  testWidgets(
    'local WebDAV search filters listed names with zero extra requests, opens folder hit, plays file hit, and shows empty state',
    (tester) async {
      final browse = FakeFolderBrowse(
        supportsServerSearch: false,
        onLevel: (folderId, pageToken, cancel) async => switch (folderId) {
          null => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'Music', name: 'Music')],
              files: [],
            ),
          ),
          'Music' => Ok(
            FolderBrowsePage(
              folders: const [CloudFolder(id: 'Music/Albums', name: 'Albums')],
              files: [webDavFile('dav-1', 'Music/Shape of You.flac')],
            ),
          ),
          'Music/Albums' => Ok(
            FolderBrowsePage(
              folders: const [],
              files: [webDavFile('dav-1', 'Music/Albums/Levitating.flac')],
            ),
          ),
          _ => const Ok(FolderBrowsePage(folders: [], files: [])),
        },
      );
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
      );

      // Open Music so Albums and Shape of You are listed in session entries.
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      final callsBeforeSearch = browse.levelCalls.length;

      // Search for "shape" matches listed file without any network call.
      await tester.enterText(find.byType(TextField), 'shape');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();

      expect(browse.levelCalls.length, callsBeforeSearch);
      expect(find.text('Thư mục và tệp'), findsOneWidget);
      expect(find.text('Shape of You'), findsOneWidget);

      // Tapping a file hit plays via ensureTrack.
      await tester.tap(find.text('Shape of You'));
      await tester.pumpAndSettle();
      expect(env.playback.calls, hasLength(1));
      expect(
        (env.playback.calls.single as PlayTracksCall).tracks,
        hasLength(1),
      );

      // Non-matching query shows empty message.
      await tester.enterText(find.byType(TextField), 'zzznomatch');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();
      expect(find.text('Không có kết quả cho “zzznomatch”.'), findsOneWidget);
      expect(find.text('Đã tìm trên Nextcloud.'), findsOneWidget);

      // Search for "albums" finds the folder hit; tapping it opens Albums and clears search.
      await tester.enterText(find.byType(TextField), 'albums');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();
      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('Nextcloud › Music'), findsOneWidget);

      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();
      expect(find.text('Levitating'), findsOneWidget);
      expect(
        tester.widget<KFolderHeader>(find.byType(KFolderHeader)).title,
        'Albums',
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        isEmpty,
      );
    },
  );

  testWidgets(
    'server-side folder search uses searchFolders when supportsServerSearch is true',
    (tester) async {
      final browse = FakeFolderBrowse(
        supportsServerSearch: true,
        onLevel: (folderId, pageToken, cancel) async =>
            const Ok(FolderBrowsePage(folders: [], files: [])),
        onSearch: (query, pageToken, cancel) async => Ok(
          FolderBrowsePage(
            folders: const [CloudFolder(id: 'srv-1', name: 'Thriller')],
            files: [webDavFile('dav-1', 'srv-1/Billie Jean.flac')],
          ),
        ),
      );
      await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});

      await tester.enterText(find.byType(TextField), 'thriller');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();

      expect(browse.searchCalls, hasLength(1));
      expect(browse.searchCalls.single.query, 'thriller');
      expect(find.text('Thư mục và tệp'), findsOneWidget);
      expect(find.text('Thriller'), findsOneWidget);
      expect(find.text('Billie Jean'), findsOneWidget);
    },
  );
}
