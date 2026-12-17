import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/online/ui/cloud/folder/folder_cloud_row.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/storage/domain/cloud/browse/browse_page.dart';
import 'package:hilody/src/storage/domain/cloud/cloud_folder.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import 'folder_cloud_test_support.dart';

void main() {
  for (final shell in [
    (name: 'mobile', width: 412.0),
    (name: 'desktop', width: 1300.0),
  ]) {
    testWidgets(
      'opens directly at viewed account root with non-tappable root row on ${shell.name} and folders before files',
      (tester) async {
        final browse = FakeFolderBrowse(
          onLevel: (folderId, pageToken, cancel) async => Ok(
            FolderBrowsePage(
              folders: const [
                CloudFolder(
                  id: 'Music',
                  name: 'Music',
                  folderCount: 3,
                  fileCount: 2,
                ),
                CloudFolder(
                  id: 'EmptyDir',
                  name: 'EmptyDir',
                  folderCount: 0,
                  fileCount: 0,
                ),
              ],
              files: [webDavFile('dav-1', 'Shape of You.flac')],
            ),
          ),
        );
        await pumpFolderCloudPage(
          tester,
          width: shell.width,
          adapters: {'dav-1': browse},
        );

        expect(find.text('WebDAV'), findsOneWidget);
        expect(find.byType(FolderRootRow), findsOneWidget);
        expect(find.text('Nextcloud'), findsOneWidget);
        expect(find.byType(KFolderHeader), findsNothing);
        expect(find.byType(KBreadcrumb), findsNothing);
        expect(find.text('3 thư mục · 2 tệp'), findsOneWidget);
        expect(find.text('Trống'), findsOneWidget);

        // Folders appear above audio files.
        final folderTop = tester.getTopLeft(find.text('Music')).dy;
        final fileTop = tester.getTopLeft(find.text('Shape of You')).dy;
        expect(folderTop, lessThan(fileTop));
      },
    );
  }

  testWidgets(
    'servers without child counts show no count line, send no extra request, and move library line under name',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => const Ok(
          FolderBrowsePage(
            folders: [
              CloudFolder(id: 'Albums', name: 'Albums'),
              CloudFolder(id: 'Podcasts', name: 'Podcasts'),
            ],
            files: [],
          ),
        ),
      );
      await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
        accounts: [
          (uid: 'dav-1', name: 'Synology', libraryKeys: const ['Albums']),
        ],
      );

      expect(browse.levelCalls, hasLength(1));
      expect(find.textContaining('thư mục'), findsNothing);
      expect(find.textContaining('tệp'), findsNothing);
      expect(find.text('Trống'), findsNothing);
      expect(find.text('Đã trong Thư viện'), findsOneWidget);

      final card = tester.widget<KMediaCard>(
        find.ancestor(
          of: find.text('Albums'),
          matching: find.byType(KMediaCard),
        ),
      );
      expect(card.line2, 'Đã trong Thư viện');
      expect(card.line3, isNull);
    },
  );

  testWidgets(
    'mobile deeper navigation uses KFolderHeader, tap steps up, system Back steps up, long press opens Go to folder',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => switch (folderId) {
          null => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'Music', name: 'Music')],
              files: [],
            ),
          ),
          'Music' => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'Music/Albums', name: 'Albums')],
              files: [],
            ),
          ),
          'Music/Albums' => const Ok(
            FolderBrowsePage(
              folders: [
                CloudFolder(
                  id: 'Music/Albums/After Hours',
                  name: 'After Hours',
                ),
              ],
              files: [],
            ),
          ),
          'Music/Albums/After Hours' => Ok(
            FolderBrowsePage(
              folders: const [],
              files: [
                webDavFile(
                  'dav-1',
                  'Music/Albums/After Hours/Blinding Lights.flac',
                ),
              ],
            ),
          ),
          _ => const Ok(FolderBrowsePage(folders: [], files: [])),
        },
      );
      await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});

      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();

      expect(find.byType(FolderRootRow), findsNothing);
      expect(find.byType(KBreadcrumb), findsNothing);
      expect(find.byType(KFolderHeader), findsOneWidget);
      final header = tester.widget<KFolderHeader>(find.byType(KFolderHeader));
      expect(header.title, 'Albums');
      expect(header.parentPath, 'Nextcloud › Music');

      // Long press opens "Đi tới thư mục" with current level selected.
      await tester.longPress(find.byType(KFolderHeader));
      await tester.pumpAndSettle();
      expect(find.text('Đi tới thư mục'), findsOneWidget);
      expect(
        tester.getSemantics(
          find
              .descendant(
                of: find.byType(SelectionRow),
                matching: find.text('Albums'),
              )
              .first,
        ),
        isSemantics(isSelected: true),
      );

      // Jumping to root returns straight to the root row.
      await tester.tap(
        find
            .descendant(
              of: find.byType(SelectionRow),
              matching: find.text('Nextcloud'),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.byType(FolderRootRow), findsOneWidget);

      // Re-enter Music › Albums and test tap on header + system Back.
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<KFolderHeader>(find.byType(KFolderHeader)).title,
        'Albums',
      );

      await tester.tap(find.byType(KFolderHeader));
      await tester.pumpAndSettle();
      expect(
        tester.widget<KFolderHeader>(find.byType(KFolderHeader)).title,
        'Music',
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(FolderRootRow), findsOneWidget);
    },
  );

  testWidgets(
    'desktop deeper navigation uses KBreadcrumb starting with account name and collapses deep paths',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => switch (folderId) {
          null => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'Music', name: 'Music')],
              files: [],
            ),
          ),
          'Music' => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'Music/Albums', name: 'Albums')],
              files: [],
            ),
          ),
          'Music/Albums' => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'Music/Albums/2020', name: '2020')],
              files: [],
            ),
          ),
          'Music/Albums/2020' => const Ok(
            FolderBrowsePage(
              folders: [
                CloudFolder(
                  id: 'Music/Albums/2020/After Hours',
                  name: 'After Hours',
                ),
              ],
              files: [],
            ),
          ),
          _ => const Ok(FolderBrowsePage(folders: [], files: [])),
        },
      );
      await pumpFolderCloudPage(
        tester,
        width: 1300,
        adapters: {'dav-1': browse},
      );

      for (final step in ['Music', 'Albums', '2020', 'After Hours']) {
        await tester.tap(find.text(step));
        await tester.pumpAndSettle();
      }

      expect(find.byType(KFolderHeader), findsNothing);
      expect(find.byType(KBreadcrumb), findsOneWidget);
      final crumb = tester.widget<KBreadcrumb>(find.byType(KBreadcrumb));
      expect(crumb.segments.map((s) => s.label).toList(), [
        'Nextcloud',
        'Music',
        'Albums',
        '2020',
        'After Hours',
      ]);

      // Clicking the collapsed "…" opens "Đi tới thư mục" with hidden level.
      await tester.tap(find.byTooltip('Các cấp bị ẩn'));
      await tester.pumpAndSettle();
      expect(find.text('Đi tới thư mục'), findsOneWidget);
      expect(find.text('Music'), findsOneWidget);

      // Choosing the hidden level jumps directly to Music.
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      expect(find.text('Albums'), findsOneWidget);

      // Clicking the account name segment returns to root.
      await tester.tap(find.text('Nextcloud'));
      await tester.pumpAndSettle();
      expect(find.byType(FolderRootRow), findsOneWidget);
    },
  );

  testWidgets(
    'tagged and untagged files render metadata accurately, tap plays via ensureTrack, and song menu matches cloud song menu',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => Ok(
          FolderBrowsePage(
            folders: const [],
            files: [
              webDavFile('dav-1', 'Music/01 - Blinding Lights.flac'),
              webDavFile('dav-1', 'Music/Espresso.mp3'),
            ],
          ),
        ),
      );
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
        seedDb: (db, ids) => insertScannedWebDavTrack(
          db,
          sourceId: ids['dav-1']!,
          uid: 'trk:blinding',
          locator: 'Music/01 - Blinding Lights.flac',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          durationMs: 200000,
        ),
      );

      // Tagged file: title, artist, duration.
      expect(find.text('Blinding Lights'), findsOneWidget);
      expect(find.text('The Weeknd'), findsOneWidget);
      expect(find.text('3:20'), findsOneWidget);

      // Untagged file: stem without extension, "Không rõ nghệ sĩ", no duration.
      expect(find.text('Espresso'), findsOneWidget);
      expect(find.text('Không rõ nghệ sĩ'), findsOneWidget);
      final untaggedCard = tester.widget<KMediaCard>(
        find.ancestor(
          of: find.text('Espresso'),
          matching: find.byType(KMediaCard),
        ),
      );
      expect(untaggedCard.top, isNull);

      // Tap untagged file plays the folder file list through ensureTrack.
      await tester.tap(find.text('Espresso'));
      await tester.pumpAndSettle();
      expect(env.playback.calls, hasLength(1));
      final call = env.playback.calls.single as PlayTracksCall;
      expect(call.tracks, hasLength(2));
      expect(call.startIndex, 1);

      // Open song menu on untagged file: standard cloud song menu without library/link/radio.
      final moreButtons = find.descendant(
        of: find.ancestor(
          of: find.text('Espresso'),
          matching: find.byType(KMediaCard),
        ),
        matching: byIconButton('Tùy chọn khác'),
      );
      await tester.tap(moreButtons);
      await tester.pumpAndSettle();
      expect(find.text('Thêm vào Yêu thích'), findsOneWidget);
      expect(find.text('Thêm vào playlist…'), findsOneWidget);
      expect(find.text('Phát tiếp theo'), findsOneWidget);
      expect(find.text('Thêm vào hàng đợi'), findsOneWidget);
      expect(find.text('Thêm vào thư viện'), findsNothing);
      expect(find.text('Sao chép link'), findsNothing);
    },
  );

  testWidgets(
    'initial root load shows skeleton, subfolder loading shows spinner, empty and load error with retry work',
    (tester) async {
      final rootGate = Completer<Result<FolderBrowsePage, SourceError>>();
      Completer<Result<FolderBrowsePage, SourceError>>? subGate;
      var failSub = true;
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          if (folderId == null) return rootGate.future;
          if (folderId == 'Empty') {
            return const Ok(FolderBrowsePage(folders: [], files: []));
          }
          if (folderId == 'Flaky') {
            final gate = subGate;
            if (gate != null) return gate.future;
            if (failSub) {
              return const Err(SourceError(SourceErrorKind.unreachable));
            }
            return Ok(
              FolderBrowsePage(
                folders: const [],
                files: [webDavFile('dav-1', 'Flaky/Levitating.flac')],
              ),
            );
          }
          return const Ok(FolderBrowsePage(folders: [], files: []));
        },
      );

      await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
        settle: false,
      );
      await tester.pump();
      await tester.pump();

      // First load at root shows skeleton list.
      expect(find.byType(KMediaCardSkeletonList), findsOneWidget);

      rootGate.complete(
        const Ok(
          FolderBrowsePage(
            folders: [
              CloudFolder(id: 'Empty', name: 'Empty'),
              CloudFolder(id: 'Flaky', name: 'Flaky'),
            ],
            files: [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(KMediaCardSkeletonList), findsNothing);
      expect(find.text('Empty'), findsOneWidget);

      // Empty subfolder shows header + empty message.
      await tester.tap(find.text('Empty'));
      await tester.pumpAndSettle();
      expect(find.byType(KFolderHeader), findsOneWidget);
      expect(find.text('Thư mục này trống.'), findsOneWidget);

      await tester.tap(find.byType(KFolderHeader));
      await tester.pumpAndSettle();

      // Subfolder loading shows header + spinner.
      subGate = Completer();
      await tester.tap(find.text('Flaky'));
      await tester.pump();
      expect(find.byType(KFolderHeader), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Load error keeps header and shows retry button.
      subGate.complete(const Err(SourceError(SourceErrorKind.unreachable)));
      subGate = null;
      await tester.pumpAndSettle();
      expect(find.byType(KFolderHeader), findsOneWidget);
      expect(find.text('Không tải được thư mục này.'), findsOneWidget);
      expect(
        find.text('Nextcloud không trả lời. Kiểm tra kết nối rồi thử lại.'),
        findsOneWidget,
      );

      // Retry succeeds and loads folder contents.
      failSub = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Levitating'), findsOneWidget);
    },
  );

  testWidgets('offline and needsLogin reuse shared cloud page states', (
    tester,
  ) async {
    final browse = FakeFolderBrowse(
      onLevel: (folderId, pageToken, cancel) async =>
          const Err(SourceError(SourceErrorKind.authFailed)),
    );
    final env = await pumpFolderCloudPage(
      tester,
      adapters: {'dav-1': browse},
      networkLevel: NetworkCostLevel.offline,
    );

    expect(find.text('Không có mạng.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);

    env.network.setLevel(NetworkCostLevel.unmetered);
    await tester.pumpAndSettle();
    expect(find.text('Nextcloud cần đăng nhập lại.'), findsOneWidget);

    await tester.tap(find.text('Đăng nhập'));
    await tester.pumpAndSettle();
    expect(env.pushed, ['/online/cloud/webdav/accounts/dav-1']);
  });

  testWidgets(
    'switching viewed account resets to the new account root and updates search hint',
    (tester) async {
      final nc = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'NC_Dir', name: 'NC_Dir')],
            files: [],
          ),
        ),
      );
      final syn = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'Syn_Dir', name: 'Syn_Dir')],
            files: [],
          ),
        ),
      );
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': nc, 'dav-2': syn},
        accounts: [
          (uid: 'dav-1', name: 'Nextcloud', libraryKeys: const []),
          (uid: 'dav-2', name: 'Synology', libraryKeys: const []),
        ],
      );

      expect(find.text('Tìm trên Nextcloud'), findsOneWidget);
      expect(find.text('NC_Dir'), findsOneWidget);

      await env.container
          .read(cloudAccountPrefsProvider.notifier)
          .select('webdav', 'dav-2');
      await tester.pumpAndSettle();

      expect(find.text('Tìm trên Synology'), findsOneWidget);
      expect(find.text('Syn_Dir'), findsOneWidget);
      expect(find.text('NC_Dir'), findsNothing);
    },
  );

  testWidgets(
    'multi-page folder paginates on scroll and keeps page 1 on page 2 failure',
    (tester) async {
      var failPage2 = true;
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          if (pageToken == null) {
            return Ok(
              FolderBrowsePage(
                folders: [
                  for (var i = 1; i <= 15; i++)
                    CloudFolder(id: 'dir-$i', name: 'Folder $i'),
                ],
                files: const [],
                nextPageToken: 'p2',
              ),
            );
          }
          if (failPage2) {
            return const Err(SourceError(SourceErrorKind.unreachable));
          }
          return const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'dir-16', name: 'Folder 16')],
              files: [],
            ),
          );
        },
      );
      await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});

      expect(find.text('Folder 1'), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2500));
      await tester.pumpAndSettle();

      expect(find.text('Folder 15'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);

      failPage2 = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Folder 16'), findsOneWidget);
    },
  );

  testWidgets(
    'deep path and very long folder names do not overflow at 200% text scale and dark theme',
    (tester) async {
      const longName =
          'A Very Long Archive Folder Name With Lossless 24bit 96kHz Recordings';
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => switch (folderId) {
          null => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'l1', name: longName)],
              files: [],
            ),
          ),
          'l1' => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'l2', name: '$longName Part Two')],
              files: [],
            ),
          ),
          _ => const Ok(FolderBrowsePage(folders: [], files: [])),
        },
      );
      await pumpFolderCloudPage(
        tester,
        width: 360,
        textScale: 2,
        brightness: Brightness.dark,
        disableAnimations: true,
        accounts: [
          (
            uid: 'dav-1',
            name: 'Nextcloud Living Room Media Server On Raspberry Pi 5',
            libraryKeys: const [''],
          ),
        ],
        adapters: {'dav-1': browse},
      );

      await tester.tap(find.text(longName));
      await tester.pumpAndSettle();
      expect(find.text('Đã trong Thư viện (cả tài khoản)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'stepping up from a deep folder scrolls the left folder back into view by id',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => switch (folderId) {
          null => Ok(
            FolderBrowsePage(
              folders: [
                for (var i = 1; i <= 25; i++)
                  CloudFolder(id: 'dir-$i', name: 'Folder $i'),
              ],
              files: const [],
            ),
          ),
          'dir-22' => const Ok(FolderBrowsePage(folders: [], files: [])),
          _ => const Ok(FolderBrowsePage(folders: [], files: [])),
        },
      );
      await pumpFolderCloudPage(
        tester,
        disableAnimations: true,
        adapters: {'dav-1': browse},
      );

      // Scroll down to reveal Folder 22 and open it.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1800));
      await tester.pumpAndSettle();
      expect(find.text('Folder 22'), findsOneWidget);

      await tester.tap(find.text('Folder 22'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<KFolderHeader>(find.byType(KFolderHeader)).title,
        'Folder 22',
      );

      // Step back up: Folder 22 must be scrolled back into view.
      await tester.tap(find.byType(KFolderHeader));
      await tester.pumpAndSettle();
      expect(find.text('Folder 22'), findsOneWidget);
    },
  );
}
