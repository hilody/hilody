import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart' show CloudSourceEntry;
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_search_controller.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/online/ui/cloud/folder/folder_cloud_row.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_cloud_source.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import 'folder_cloud_test_support.dart';

/// A folder source under the WebDAV name that searches the open folder.
class _SearchingSource extends FakeCloudSource {
  _SearchingSource() : super(FakeCloudServer());

  @override
  String get kind => 'webdav';

  @override
  CloudSourceTraits get traits => const CloudSourceTraits(
    browseView: CloudBrowseView.folder,
    savesCollections: false,
    scansIntoLibrary: false,
    hasFileNames: true,
    refreshesSongs: false,
    loginInKeyring: false,
    songsDirectlyInFolder: false,
    searchesOpenFolder: true,
  );
}

class _ScopedBrowse extends FakeFolderBrowse implements FolderScopedSearch {
  _ScopedBrowse({required super.onLevel, super.onSearch})
    : super(supportsServerSearch: true);

  final asked = <String>[];

  @override
  Future<Result<FolderBrowsePage, SourceError>> searchInFolder(
    String folderId,
    String query, {
    String? pageToken,
    required CancelToken cancel,
  }) async {
    asked.add('$folderId:$query');
    return const Err(SourceError(SourceErrorKind.unreachable));
  }
}

CloudKind _searchingKind() => CloudKind(
  CloudSourceEntry(
    source: _SearchingSource(),
    name: (_) => 'Folders',
    shortName: (_) => 'Folders',
    icon: KIcons.placeholder,
    hint: (_) => '',
    emptyText: (_) => '',
    accountPage: (_, {uid, prefill, setupPath}) => const SizedBox.shrink(),
  ),
);

void main() {
  testWidgets('signing in again reads the folder that was refused', (
    tester,
  ) async {
    var refused = true;
    final env = await pumpFolderCloudPage(
      tester,
      adapters: {
        'dav-1': _ScopedBrowse(
          onLevel: (_, _, _) async => refused
              ? const Err(SourceError(SourceErrorKind.authFailed))
              : const Ok(
                  FolderBrowsePage(
                    folders: [CloudFolder(id: 'pop', name: 'Pop Classics')],
                    files: [],
                  ),
                ),
        ),
      },
      kind: _searchingKind(),
    );
    expect(env.sync.status('dav-1').phase, SyncPhase.needsLogin);
    expect(find.text('Pop Classics'), findsNothing);

    refused = false;
    env.sync.clearAuthFailed('dav-1');
    await tester.pumpAndSettle();
    expect(find.text('Pop Classics'), findsOneWidget);
  });

  testWidgets('another account is not searched in the folder of the last one', (
    tester,
  ) async {
    _ScopedBrowse browse() => _ScopedBrowse(
      onLevel: (folderId, _, _) async => const Ok(
        FolderBrowsePage(
          folders: [CloudFolder(id: 'pop', name: 'Pop Classics')],
          files: [],
        ),
      ),
      onSearch: (_, _, _) async =>
          const Ok(FolderBrowsePage(folders: [], files: [])),
    );
    final first = browse();
    final second = browse();
    final env = await pumpFolderCloudPage(
      tester,
      adapters: {'dav-1': first, 'dav-2': second},
      accounts: const [
        (uid: 'dav-1', name: 'One', libraryKeys: []),
        (uid: 'dav-2', name: 'Two', libraryKeys: []),
      ],
      kind: _searchingKind(),
    );
    await tester.tap(find.text('Pop Classics'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'quen');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(first.asked, ['pop:quen']);

    await env.container
        .read(cloudAccountPrefsProvider.notifier)
        .select('webdav', 'dav-2');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(second.asked, isEmpty);
    expect(second.searchCalls.map((c) => c.query), ['quen']);
  });

  testWidgets('the search of an open folder stays in it, also on retry', (
    tester,
  ) async {
    final browse = _ScopedBrowse(
      onLevel: (folderId, _, _) async => Ok(
        folderId == null
            ? const FolderBrowsePage(
                folders: [CloudFolder(id: 'pop', name: 'Pop Classics')],
                files: [],
              )
            : FolderBrowsePage(
                folders: const [],
                files: [webDavFile('dav-1', 'pop/Quen.mp3')],
              ),
      ),
    );
    await pumpFolderCloudPage(
      tester,
      adapters: {'dav-1': browse},
      kind: _searchingKind(),
    );
    expect(find.text('Tìm trên Nextcloud'), findsOneWidget);

    await tester.tap(find.text('Pop Classics'));
    await tester.pumpAndSettle();
    expect(find.text('Tìm trong Pop Classics'), findsOneWidget);
    expect(browse.levelCalls, hasLength(2));

    await tester.enterText(find.byType(TextField), 'quen');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Trong Pop Classics'), findsOneWidget);
    expect(find.text('Chưa hỏi được máy chủ'), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(browse.asked, ['pop:quen', 'pop:quen']);
    expect(browse.levelCalls, hasLength(2));
  });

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

      final menuHeader = find.byType(MenuHeaderView);
      expect(menuHeader, findsOneWidget);
      expect(
        find.descendant(of: menuHeader, matching: find.text('Nextcloud')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: menuHeader, matching: find.text('2 thư mục')),
        findsOneWidget,
      );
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
    'stale Undo after a superseding library folder change shows localized feedback',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'Music', name: 'Music')],
            files: [],
          ),
        ),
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

      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thêm vào thư viện'));
      await tester.pumpAndSettle();
      expect(await env.liveFolderKeys('dav-1'), ['Music']);
      expect(find.text('Hoàn tác'), findsOneWidget);

      // Supersede the receipt before Undo is tapped.
      await env.repo.removeLibraryFolder('dav-1', 'Music');
      expect(await env.liveFolderKeys('dav-1'), isEmpty);

      await tester.tap(find.text('Hoàn tác'));
      await tester.pumpAndSettle();
      expect(
        find.text('Không thể hoàn tác vì danh sách thư mục đã thay đổi'),
        findsOneWidget,
      );
      expect(await env.liveFolderKeys('dav-1'), isEmpty);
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

      // Open Music so Albums and Shape of You are listed in session entries,
      // then return to root so opening Albums from search must use its walked
      // trail rather than appending to the current folder.
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(KFolderHeader));
      await tester.pumpAndSettle();
      expect(find.byType(FolderRootRow), findsOneWidget);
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

      // Search for "albums" from root finds the folder hit; tapping it opens
      // Albums on its walked trail (Nextcloud › Music) and clears search.
      await tester.enterText(find.byType(TextField), 'albums');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();
      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('Nextcloud › Music'), findsOneWidget);

      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();
      expect(find.text('Levitating'), findsOneWidget);
      final albumsHeader = tester.widget<KFolderHeader>(
        find.byType(KFolderHeader),
      );
      expect(albumsHeader.title, 'Albums');
      expect(albumsHeader.parentPath, 'Nextcloud › Music');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        isEmpty,
      );

      // Stepping up from Albums goes to Music, not straight to root.
      await tester.tap(find.byType(KFolderHeader));
      await tester.pumpAndSettle();
      expect(
        tester.widget<KFolderHeader>(find.byType(KFolderHeader)).title,
        'Music',
      );
    },
  );

  testWidgets(
    'local search updates when matching listing arrives after the query was typed',
    (tester) async {
      final gateA = Completer<Result<FolderBrowsePage, SourceError>>();
      final browseA = FakeFolderBrowse(
        supportsServerSearch: false,
        onLevel: (folderId, pageToken, cancel) => gateA.future,
      );
      await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browseA},
        settle: false,
      );
      await tester.pump();
      await tester.pump();

      // Type query while A's initial root listing is still pending.
      await tester.enterText(find.byType(TextField), 'music');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Không có kết quả cho “music”.'), findsOneWidget);

      // Completing A's listing updates the active local filter with zero search calls.
      gateA.complete(
        const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'a-music', name: 'Music A')],
            files: [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Music A'), findsOneWidget);
      expect(browseA.searchCalls, isEmpty);
    },
  );

  testWidgets(
    'retained local search stays account-scoped when switching to B while A is still pending',
    (tester) async {
      final gateA = Completer<Result<FolderBrowsePage, SourceError>>();
      final gateB = Completer<Result<FolderBrowsePage, SourceError>>();
      final browseA = FakeFolderBrowse(
        supportsServerSearch: false,
        onLevel: (folderId, pageToken, cancel) => gateA.future,
      );
      final browseB = FakeFolderBrowse(
        supportsServerSearch: false,
        onLevel: (folderId, pageToken, cancel) => gateB.future,
      );
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browseA, 'dav-2': browseB},
        accounts: [
          (uid: 'dav-1', name: 'Nextcloud', libraryKeys: const []),
          (uid: 'dav-2', name: 'Synology', libraryKeys: const []),
        ],
        settle: false,
      );
      await tester.pump();
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'music');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Đã tìm trên Nextcloud.'), findsOneWidget);

      await env.container
          .read(cloudAccountPrefsProvider.notifier)
          .select('webdav', 'dav-2');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Đã tìm trên Synology.'), findsOneWidget);

      // Late completion for A must not appear under B.
      gateA.complete(
        const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'late-a', name: 'Late Music A')],
            files: [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Late Music A'), findsNothing);

      // Completing B's listing updates B's active local search immediately.
      gateB.complete(
        const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'b-music', name: 'Music B')],
            files: [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Music B'), findsOneWidget);
      expect(find.text('Late Music A'), findsNothing);
      expect(browseB.searchCalls, isEmpty);
    },
  );

  testWidgets(
    'account round trip A -> B -> A preserves search hit parents and slash-containing opaque ids do not fabricate parents or coverage',
    (tester) async {
      final browseA = FakeFolderBrowse(
        supportsServerSearch: false,
        onLevel: (folderId, pageToken, cancel) async => switch (folderId) {
          null => const Ok(
            FolderBrowsePage(
              folders: [
                CloudFolder(id: 'opaque-music', name: 'Music'),
                CloudFolder(id: 'opaque-music/bonus', name: 'Slash Root'),
              ],
              files: [],
            ),
          ),
          'opaque-music' => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'opaque-albums', name: 'Albums')],
              files: [],
            ),
          ),
          'opaque-albums' => Ok(
            FolderBrowsePage(
              folders: const [],
              files: [webDavFile('dav-1', 'opaque-albums/Starboy.flac')],
            ),
          ),
          _ => const Ok(FolderBrowsePage(folders: [], files: [])),
        },
      );
      final browseB = FakeFolderBrowse(
        supportsServerSearch: false,
        onLevel: (folderId, pageToken, cancel) async => const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'b-root', name: 'Other')],
            files: [],
          ),
        ),
      );
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browseA, 'dav-2': browseB},
        accounts: [
          (
            uid: 'dav-1',
            name: 'Nextcloud',
            libraryKeys: const ['opaque-music'],
          ),
          (uid: 'dav-2', name: 'Synology', libraryKeys: const []),
        ],
      );

      // Unrelated slash-containing id at root must NOT inherit coverage from opaque-music.
      final slashCard = tester.widget<KMediaCard>(
        find.ancestor(
          of: find.text('Slash Root'),
          matching: find.byType(KMediaCard),
        ),
      );
      expect(slashCard.line2, isNull);
      expect(slashCard.line3, isNull);

      // Walk into Music on A so Albums is discovered, then round-trip A -> B -> A.
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      expect(find.text('Albums'), findsOneWidget);

      await env.container
          .read(cloudAccountPrefsProvider.notifier)
          .select('webdav', 'dav-2');
      await tester.pumpAndSettle();
      expect(find.text('Other'), findsOneWidget);

      await env.container
          .read(cloudAccountPrefsProvider.notifier)
          .select('webdav', 'dav-1');
      await tester.pumpAndSettle();

      // Search "albums" on A after round trip: parent trail survives and Back goes to Music.
      await tester.enterText(find.byType(TextField), 'albums');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();
      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('Nextcloud › Music'), findsOneWidget);

      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();
      final header = tester.widget<KFolderHeader>(find.byType(KFolderHeader));
      expect(header.title, 'Albums');
      expect(header.parentPath, 'Nextcloud › Music');

      await tester.tap(find.byType(KFolderHeader));
      await tester.pumpAndSettle();
      expect(
        tester.widget<KFolderHeader>(find.byType(KFolderHeader)).title,
        'Music',
      );

      // Search "slash" for the slash-containing root id: no fabricated parent or coverage.
      await tester.enterText(find.byType(TextField), 'slash');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();
      expect(find.text('Slash Root'), findsOneWidget);
      expect(find.text('Nextcloud › /'), findsOneWidget);
      expect(find.text('Nextcloud › opaque-music'), findsNothing);
      final searchSlashCard = tester.widget<KMediaCard>(
        find.ancestor(
          of: find.text('Slash Root'),
          matching: find.byType(KMediaCard),
        ),
      );
      expect(searchSlashCard.line3, isNull);

      // Menu header for root search hit shows account name without trailing slash.
      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text('Slash Root'),
            matching: find.byType(KMediaCard),
          ),
          matching: byIconButton('Tùy chọn khác'),
        ),
      );
      await tester.pumpAndSettle();
      final menuHeader = find.byType(MenuHeaderView);
      expect(menuHeader, findsOneWidget);
      expect(
        find.descendant(of: menuHeader, matching: find.text('Nextcloud')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: menuHeader, matching: find.text('Nextcloud › /')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'server-side folder search uses searchFolders when supportsServerSearch is true and continues past an empty page with token',
    (tester) async {
      final browse = FakeFolderBrowse(
        supportsServerSearch: true,
        onLevel: (folderId, pageToken, cancel) async =>
            const Ok(FolderBrowsePage(folders: [], files: [])),
        onSearch: (query, pageToken, cancel) async {
          if (pageToken == null) {
            return const Ok(
              FolderBrowsePage(folders: [], files: [], nextPageToken: 's2'),
            );
          }
          return Ok(
            FolderBrowsePage(
              folders: const [CloudFolder(id: 'srv-1', name: 'Thriller')],
              files: [webDavFile('dav-1', 'srv-1/Billie Jean.flac')],
            ),
          );
        },
      );
      await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});

      await tester.enterText(find.byType(TextField), 'thriller');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();

      expect(browse.searchCalls, hasLength(2));
      expect(browse.searchCalls.first.query, 'thriller');
      expect(browse.searchCalls.last.pageToken, 's2');
      expect(find.text('Không có kết quả cho “thriller”.'), findsNothing);
      expect(find.text('Thư mục và tệp'), findsOneWidget);
      expect(find.text('Thriller'), findsOneWidget);
      expect(find.text('Billie Jean'), findsOneWidget);
    },
  );

  testWidgets('empty search message on WebDAV uses approved mockup wording', (
    tester,
  ) async {
    final localBrowse = FakeFolderBrowse(
      supportsServerSearch: false,
      onLevel: (folderId, pageToken, cancel) async => const Ok(
        FolderBrowsePage(
          folders: [CloudFolder(id: 'Albums', name: 'Albums')],
          files: [],
        ),
      ),
    );
    await pumpFolderCloudPage(tester, adapters: {'dav-1': localBrowse});

    await tester.enterText(find.byType(TextField), 'Phut');
    await tester.pump(CloudSearchController.debounceDuration);
    await tester.pumpAndSettle();

    expect(find.text('Không có kết quả cho “Phut”.'), findsOneWidget);
    expect(find.text('Đã tìm trên Nextcloud.'), findsOneWidget);
  });

  testWidgets(
    'empty search message on server-search folder accounts uses approved mockup wording',
    (tester) async {
      final serverBrowse = FakeFolderBrowse(
        supportsServerSearch: true,
        onLevel: (folderId, pageToken, cancel) async =>
            const Ok(FolderBrowsePage(folders: [], files: [])),
        onSearch: (query, pageToken, cancel) async =>
            const Ok(FolderBrowsePage(folders: [], files: [])),
      );
      await pumpFolderCloudPage(tester, adapters: {'dav-1': serverBrowse});

      await tester.enterText(find.byType(TextField), 'Phut');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();

      expect(find.text('Không có kết quả cho “Phut”.'), findsOneWidget);
      expect(find.text('Đã tìm trên Nextcloud.'), findsOneWidget);
    },
  );
}
