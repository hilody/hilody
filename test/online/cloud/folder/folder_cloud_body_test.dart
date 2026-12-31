import 'dart:async';
import 'dart:convert';
import 'dart:ui' show SemanticsAction;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_result.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_lookup.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_services.dart';
import 'package:hilody/src/online/ui/states/online_clock.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody/src/online/ui/cloud/accounts/account_row.dart';
import 'package:hilody/src/online/ui/cloud/accounts/account_status_band.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_search_controller.dart';
import 'package:hilody/src/library/state/cloud/browse/folder_browse_controller.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/online/ui/cloud/folder/folder_cloud_row.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_cover.dart';
import 'package:hilody/src/online/ui/cloud/page/cloud_page_states.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/cloud_lock.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/cloud_kinds.dart';
import 'folder_cloud_test_support.dart';

void main() {
  group('a root that lists the Library', _scannedFolderTests);

  group('rows that stay', _emptyFirstPageTests);

  group('a source that stops answering', _failedReadTests);

  testWidgets('a browse that fails is logged by kind and pause, nothing else', (
    tester,
  ) async {
    final lines = <String>[];
    final logs = Logger.root.onRecord.listen(
      (record) => lines.add('${record.loggerName}: ${record.message}'),
    );
    addTearDown(logs.cancel);
    await pumpFolderCloudPage(
      tester,
      adapters: {
        'dav-1': FakeFolderBrowse(
          onLevel: (folderId, pageToken, cancel) async => const Err(
            SourceError(
              SourceErrorKind.rateLimited,
              retryAfter: Duration(seconds: 24),
            ),
          ),
        ),
      },
    );

    expect(lines.where((line) => line.startsWith('cloud.browse')), [
      'cloud.browse: browse failed: rateLimited, wait 24 s',
    ]);
  });

  testWidgets('a row shows the artist and cover of a file whose tags are not '
      'read yet', (tester) async {
    final asked = <String>[];
    await pumpFolderCloudPage(
      tester,
      adapters: {
        'dav-1': FakeFolderBrowse(
          onLevel: (folderId, pageToken, cancel) async => Ok(
            FolderBrowsePage(
              folders: const [],
              files: const [
                CloudSongItem(
                  accountUid: 'dav-1',
                  locator: '01.mp3',
                  relPath: '01.mp3',
                  listedCover: true,
                ),
              ],
            ),
          ),
        ),
      },
      seedDb: (db, sourceIds) => db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 'unread',
              sourceId: sourceIds['dav-1']!,
              locator: '01.mp3',
              relPath: '01.mp3',
              title: 'Listed Title',
              artist: const Value('Listed Artist'),
              coverKey: const Value('cover-1'),
              addedAt: 1,
              updatedAt: 1,
            ),
          ),
      extraOverrides: [
        cloudFileCoverProvider.overrideWithValue((uid, locator, cancel) async {
          asked.add(locator);
          return const Ok(null);
        }),
      ],
    );

    expect(find.text('Listed Title'), findsOneWidget);
    expect(find.text('Listed Artist'), findsOneWidget);
    expect(
      tester.widget<CloudCover>(find.byType(CloudCover)).localCoverKey,
      'cover-1',
    );
    // The row's own cover wins: the source is not asked for its picture.
    expect(asked, isEmpty);
  });

  testWidgets('a row without a track shows what its listing says and asks its '
      'source for the picture', (tester) async {
    final asked = <String>[];
    await pumpFolderCloudPage(
      tester,
      adapters: {
        'dav-1': FakeFolderBrowse(
          onLevel: (folderId, pageToken, cancel) async => Ok(
            FolderBrowsePage(
              folders: const [],
              files: [
                const CloudSongItem(
                  accountUid: 'dav-1',
                  locator: '01.mp3',
                  relPath: '01.mp3',
                  listedTitle: 'Listed Title',
                  listedArtist: 'Listed Artist',
                  listedCover: true,
                ),
                webDavFile('dav-1', '02.mp3'),
              ],
            ),
          ),
        ),
      },
      extraOverrides: [
        cloudFileCoverProvider.overrideWithValue((uid, locator, cancel) async {
          asked.add(locator);
          return const Ok(null);
        }),
      ],
    );

    expect(find.text('Listed Title'), findsOneWidget);
    expect(find.text('Listed Artist'), findsOneWidget);
    expect(asked, ['01.mp3']);
  });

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
        expect(
          tester
              .getSemantics(find.byType(FolderRootRow))
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isFalse,
        );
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
      expect(bySheetIconButton('Thêm vào Yêu thích'), findsOneWidget);
      expect(byMenuAction('Thêm vào playlist…'), findsOneWidget);
      expect(byMenuAction('Phát tiếp theo'), findsOneWidget);
      expect(byMenuAction('Thêm vào cuối hàng đợi'), findsOneWidget);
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

      // Subfolder loading shows header + accessible bare loading indicator.
      subGate = Completer();
      await tester.tap(find.text('Flaky'));
      await tester.pump();
      expect(find.byType(KFolderHeader), findsOneWidget);
      final loading = find.bySemanticsLabel('Đang tải thư mục');
      expect(loading, findsOneWidget);
      expect(
        tester.getSemantics(loading),
        isSemantics(label: 'Đang tải thư mục', isLiveRegion: true),
      );
      expect(find.text('Đang tải thư mục'), findsNothing);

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

  testWidgets('the open folder is still open when the network comes back', (
    tester,
  ) async {
    final browse = FakeFolderBrowse(
      onLevel: (folderId, pageToken, cancel) async => Ok(
        FolderBrowsePage(
          folders: [
            folderId == null
                ? const CloudFolder(id: 'music', name: 'Music')
                : const CloudFolder(id: 'music/pop', name: 'Pop'),
          ],
          files: const [],
        ),
      ),
    );
    final env = await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});
    await tester.tap(find.text('Music'));
    await tester.pumpAndSettle();
    expect(find.text('Pop'), findsOneWidget);

    env.network.setLevel(NetworkCostLevel.offline);
    await tester.pumpAndSettle();
    expect(find.text('Không có mạng.'), findsOneWidget);

    env.network.setLevel(NetworkCostLevel.unmetered);
    await tester.pumpAndSettle();
    expect(find.text('Pop'), findsOneWidget);
    expect(
      env.container.read(folderBrowseControllerProvider('webdav')).trailIds,
      ['music'],
    );
  });

  testWidgets(
    'a folder the lost network left empty is read when it comes back',
    (tester) async {
      var reachable = false;
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => folderId == null
            ? const Ok(
                FolderBrowsePage(
                  folders: [CloudFolder(id: 'music', name: 'Music')],
                  files: [],
                ),
              )
            : reachable
            ? const Ok(
                FolderBrowsePage(
                  folders: [CloudFolder(id: 'music/pop', name: 'Pop')],
                  files: [],
                ),
              )
            : const Err(SourceError(SourceErrorKind.unreachable)),
      );
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
      );
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      expect(find.text('Không tải được thư mục này.'), findsOneWidget);

      env.network.setLevel(NetworkCostLevel.offline);
      await tester.pumpAndSettle();
      reachable = true;
      env.network.setLevel(NetworkCostLevel.unmetered);
      await tester.pumpAndSettle();
      expect(find.text('Pop'), findsOneWidget);
    },
  );

  testWidgets('a next page the lost network broke is read when it comes back', (
    tester,
  ) async {
    var reachable = false;
    final tokens = <String?>[];
    final browse = FakeFolderBrowse(
      onLevel: (folderId, pageToken, cancel) async {
        tokens.add(pageToken);
        if (pageToken == null) {
          return const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'music', name: 'Music')],
              files: [],
              nextPageToken: 'p2',
            ),
          );
        }
        return reachable
            ? const Ok(
                FolderBrowsePage(
                  folders: [CloudFolder(id: 'pop', name: 'Pop')],
                  files: [],
                ),
              )
            : const Err(SourceError(SourceErrorKind.offline));
      },
    );
    final env = await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});
    expect(find.text('Thử lại'), findsOneWidget);

    env.network.setLevel(NetworkCostLevel.offline);
    await tester.pumpAndSettle();
    reachable = true;
    env.network.setLevel(NetworkCostLevel.unmetered);
    await tester.pumpAndSettle();

    expect(tokens, [null, 'p2', 'p2']);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Pop'), findsOneWidget);
    expect(find.text('Thử lại'), findsNothing);
  });

  // A limited server is left to its own countdown.
  for (final (kind, tokensAfter) in [
    (SourceErrorKind.timeout, [null, 'p2', 'p2']),
    (SourceErrorKind.rateLimited, [null, 'p2']),
  ]) {
    testWidgets(
      'a next page broken by ${kind.name}, when the network returns',
      (tester) async {
        var reachable = false;
        final tokens = <String?>[];
        final browse = FakeFolderBrowse(
          onLevel: (folderId, pageToken, cancel) async {
            tokens.add(pageToken);
            if (pageToken == null) {
              return const Ok(
                FolderBrowsePage(
                  folders: [CloudFolder(id: 'music', name: 'Music')],
                  files: [],
                  nextPageToken: 'p2',
                ),
              );
            }
            return reachable
                ? const Ok(
                    FolderBrowsePage(
                      folders: [CloudFolder(id: 'pop', name: 'Pop')],
                      files: [],
                    ),
                  )
                : Err(SourceError(kind));
          },
        );
        final env = await pumpFolderCloudPage(
          tester,
          adapters: {'dav-1': browse},
        );
        expect(tokens, [null, 'p2']);

        env.network.setLevel(NetworkCostLevel.offline);
        await tester.pumpAndSettle();
        reachable = true;
        env.network.setLevel(NetworkCostLevel.unmetered);
        await tester.pumpAndSettle();

        expect(tokens, tokensAfter);
        expect(find.text('Music'), findsOneWidget);
      },
    );
  }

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
    'switching viewed account resets initial skeleton and scroll position to the new account root and updates search hint',
    (tester) async {
      final synGate = Completer<Result<FolderBrowsePage, SourceError>>();
      addTearDown(() {
        if (!synGate.isCompleted) {
          synGate.complete(const Ok(FolderBrowsePage(folders: [], files: [])));
        }
      });
      final nc = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => Ok(
          FolderBrowsePage(
            folders: [
              for (var i = 1; i <= 25; i++)
                CloudFolder(id: 'nc-$i', name: 'NC Dir $i'),
            ],
            files: const [],
          ),
        ),
      );
      final syn = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) => synGate.future,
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
      expect(find.text('NC Dir 1'), findsOneWidget);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1000));
      await tester.pumpAndSettle();
      final scrollBefore = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      expect(scrollBefore.offset, greaterThan(0));

      await env.container
          .read(cloudAccountPrefsProvider.notifier)
          .select('webdav', 'dav-2');
      await tester.pump();
      await tester.pump();
      expect(find.byType(KMediaCardSkeletonList), findsOneWidget);

      synGate.complete(
        Ok(
          FolderBrowsePage(
            folders: [
              for (var i = 1; i <= 25; i++)
                CloudFolder(id: 'syn-$i', name: 'Syn Dir $i'),
            ],
            files: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollAfter = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      expect(scrollAfter.offset, 0);
      expect(find.text('Tìm trên Synology'), findsOneWidget);
      expect(find.text('Syn Dir 1'), findsOneWidget);
      expect(find.text('NC Dir 1'), findsNothing);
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
    'rate-limited 429 on page 2 keeps footer retry and loads the retained token on retry',
    (tester) async {
      var failPage2 = true;
      final requestedTokens = <String?>[];
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          requestedTokens.add(pageToken);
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
            return const Err(
              SourceError(SourceErrorKind.rateLimited, statusCode: 429),
            );
          }
          return const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'dir-16', name: 'Folder 16')],
              files: [],
            ),
          );
        },
      );
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
      );

      expect(find.text('Folder 1'), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2500));
      await tester.pumpAndSettle();

      expect(
        env.container
            .read(folderBrowseControllerProvider('webdav'))
            .loadMoreFailed,
        isTrue,
      );
      expect(find.text('Folder 15'), findsOneWidget);
      expect(find.byType(CloudServerBusyNotice), findsNothing);
      expect(find.text('Không tải được trang tiếp theo.'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      expect(find.text('Đang tải thêm…'), findsNothing);

      failPage2 = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Folder 16'), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
      expect(requestedTokens, [null, 'p2', 'p2']);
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
    'stepping up from a deep folder scrolls the left folder back into view and reveals via KFastScroller',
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

      // Step back up: KFastScroller reveals index 21 and scrolls it into view.
      await tester.tap(find.byType(KFolderHeader));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .state<KFastScrollerState>(find.byType(KFastScroller))
            .debugFlashIndex,
        21,
      );
      await tester.pumpAndSettle();
      expect(find.text('Folder 22'), findsOneWidget);
    },
  );

  testWidgets(
    'clearing search after returning from a deep folder does not replay the reveal flash',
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

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1800));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Folder 22'));
      await tester.pumpAndSettle();

      // Step back up: reveal flashes Folder 22 (index 21) once and settles.
      await tester.tap(find.byType(KFolderHeader));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .state<KFastScrollerState>(find.byType(KFastScroller))
            .debugFlashIndex,
        21,
      );
      await tester.pumpAndSettle();

      // Enter search and clear it: fresh scroller must not replay the old reveal.
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();
      expect(find.text('Không có kết quả cho “zzz”.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .state<KFastScrollerState>(find.byType(KFastScroller))
            .debugFlashIndex,
        isNull,
      );
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'stepping up from a folder on a later page keeps that folder in the list and reveals it',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          if (folderId == null) {
            if (pageToken == null) {
              return Ok(
                FolderBrowsePage(
                  folders: [
                    for (var i = 1; i <= 24; i++)
                      CloudFolder(id: 'dir-$i', name: 'Folder $i'),
                  ],
                  files: const [],
                  nextPageToken: 'p2',
                ),
              );
            }
            return Ok(
              FolderBrowsePage(
                folders: [
                  for (var i = 25; i <= 30; i++)
                    CloudFolder(id: 'dir-$i', name: 'Folder $i'),
                ],
                files: const [],
              ),
            );
          }
          return const Ok(FolderBrowsePage(folders: [], files: []));
        },
      );
      await pumpFolderCloudPage(
        tester,
        disableAnimations: true,
        adapters: {'dav-1': browse},
      );

      // Scroll through page 1 so page 2 loads and Folder 30 appears.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2500));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1200));
      await tester.pumpAndSettle();
      expect(find.text('Folder 30'), findsOneWidget);

      await tester.tap(find.text('Folder 30'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<KFolderHeader>(find.byType(KFolderHeader)).title,
        'Folder 30',
      );

      // Stepping up keeps page 2 loaded and reveals Folder 30 (index 29).
      await tester.tap(find.byType(KFolderHeader));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .state<KFastScrollerState>(find.byType(KFastScroller))
            .debugFlashIndex,
        29,
      );
      await tester.pumpAndSettle();
      expect(find.text('Folder 30'), findsOneWidget);
    },
  );

  testWidgets(
    'empty page with continuation token fetches the next page instead of showing empty folder',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          if (pageToken == null) {
            return const Ok(
              FolderBrowsePage(folders: [], files: [], nextPageToken: 'p2'),
            );
          }
          return const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'p2-dir', name: 'Late Folder')],
              files: [],
            ),
          );
        },
      );
      await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});

      expect(find.text('Thư mục này trống.'), findsNothing);
      expect(find.text('Late Folder'), findsOneWidget);
    },
  );

  testWidgets(
    'busy 429 during refresh keeps previous content with one passive notice even alongside sync busy',
    (tester) async {
      var busy = false;
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          if (busy) {
            return const Err(
              SourceError(SourceErrorKind.rateLimited, statusCode: 429),
            );
          }
          return const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'Music', name: 'Music')],
              files: [],
            ),
          );
        },
      );
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
      );
      expect(find.text('Music'), findsOneWidget);

      // Refresh hitting 429 keeps Music and renders one passive busy strip.
      busy = true;
      await env.container
          .read(folderBrowseControllerProvider('webdav').notifier)
          .refresh();
      await tester.pumpAndSettle();

      expect(find.text('Music'), findsOneWidget);
      expect(find.byType(CloudServerBusyNotice), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);

      // Concurrent sync busy must not render a second busy strip.
      env.sync.setStatus('dav-1', const CloudSyncStatus(SyncPhase.rateLimited));
      await tester.pumpAndSettle();
      expect(find.text('Music'), findsOneWidget);
      expect(find.byType(CloudServerBusyNotice), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
    },
  );

  testWidgets(
    'busy 429 during refresh with a retained page token keeps passive notice and hides footer error',
    (tester) async {
      var busy = false;
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          if (busy) {
            return const Err(
              SourceError(SourceErrorKind.rateLimited, statusCode: 429),
            );
          }
          if (pageToken == null) {
            return Ok(
              FolderBrowsePage(
                folders: [
                  for (var i = 1; i <= 25; i++)
                    CloudFolder(id: 'dir-$i', name: 'Folder $i'),
                ],
                files: const [],
                nextPageToken: 'p2',
              ),
            );
          }
          return const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'dir-26', name: 'Folder 26')],
              files: [],
            ),
          );
        },
      );
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
      );
      expect(find.text('Folder 1'), findsOneWidget);

      busy = true;
      await env.container
          .read(folderBrowseControllerProvider('webdav').notifier)
          .refresh();
      await tester.pumpAndSettle();

      final browseState = env.container.read(
        folderBrowseControllerProvider('webdav'),
      );
      expect(browseState.hasMore, isTrue);
      expect(browseState.nextPageToken, 'p2');
      expect(browseState.loadMoreFailed, isFalse);
      expect(find.text('Folder 1'), findsOneWidget);
      expect(find.byType(CloudServerBusyNotice), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);

      // Scrolling to the end while refresh is busy must not show a footer
      // retry or a stuck loading-more indicator.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2500));
      await tester.pumpAndSettle();
      expect(find.text('Folder 25'), findsOneWidget);
      expect(find.byType(CloudServerBusyNotice), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
      expect(find.text('Đang tải thêm…'), findsNothing);
    },
  );

  testWidgets(
    'initial 429 without previous content shows buttonless notice and recovers via pull-to-refresh and auto-reload',
    (tester) async {
      var initialBusy = true;
      final initialBrowse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          if (initialBusy) {
            return const Err(
              SourceError(
                SourceErrorKind.rateLimited,
                statusCode: 429,
                retryAfter: Duration(seconds: 20),
              ),
            );
          }
          return const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'Jazz', name: 'Jazz')],
              files: [],
            ),
          );
        },
      );
      await pumpFolderCloudPage(tester, adapters: {'dav-1': initialBrowse});
      expect(find.byType(CloudServerBusyNotice), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);

      initialBusy = false;
      await tester.fling(
        find.byType(CloudServerBusyNotice),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('Jazz'), findsOneWidget);
      expect(find.byType(CloudServerBusyNotice), findsNothing);
    },
  );

  testWidgets(
    'folder search rateLimited shows buttonless busy notice and auto-reloads after Retry-After',
    (tester) async {
      var searchBusy = true;
      final browse = FakeFolderBrowse(
        supportsServerSearch: true,
        onLevel: (folderId, pageToken, cancel) async => const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'Music', name: 'Music')],
            files: [],
          ),
        ),
        onSearch: (query, pageToken, cancel) async {
          if (searchBusy) {
            return const Err(
              SourceError(
                SourceErrorKind.rateLimited,
                statusCode: 503,
                retryAfter: Duration(seconds: 3),
              ),
            );
          }
          return const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'Rock', name: 'Rock Classics')],
              files: [],
            ),
          );
        },
      );
      await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});

      await tester.enterText(find.byType(TextField), 'Rock');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.byType(CloudServerBusyNotice), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);

      searchBusy = false;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Rock Classics'), findsOneWidget);
      expect(find.byType(CloudServerBusyNotice), findsNothing);
    },
  );

  testWidgets(
    'partial folder counts show Empty only when both counts are known zero in row and menu',
    (tester) async {
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async => const Ok(
          FolderBrowsePage(
            folders: [
              CloudFolder(
                id: 'both-zero',
                name: 'Both Zero',
                folderCount: 0,
                fileCount: 0,
              ),
              CloudFolder(
                id: 'zero-dirs-unknown-files',
                name: 'Zero Dirs Unknown Files',
                folderCount: 0,
                fileCount: null,
              ),
              CloudFolder(
                id: 'unknown-dirs-zero-files',
                name: 'Unknown Dirs Zero Files',
                folderCount: null,
                fileCount: 0,
              ),
              CloudFolder(
                id: 'known-dirs-only',
                name: 'Known Dirs Only',
                folderCount: 2,
                fileCount: null,
              ),
              CloudFolder(
                id: 'known-files-only',
                name: 'Known Files Only',
                folderCount: null,
                fileCount: 4,
              ),
            ],
            files: [],
          ),
        ),
      );
      await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});

      KMediaCard cardFor(String name) => tester.widget<KMediaCard>(
        find.ancestor(of: find.text(name), matching: find.byType(KMediaCard)),
      );

      expect(cardFor('Both Zero').line2, 'Trống');
      expect(cardFor('Zero Dirs Unknown Files').line2, isNull);
      expect(cardFor('Unknown Dirs Zero Files').line2, isNull);
      expect(cardFor('Known Dirs Only').line2, '2 thư mục');
      expect(cardFor('Known Files Only').line2, '4 tệp');
      expect(find.text('Trống'), findsOneWidget);

      // Menu header for partial-zero folders must also omit "Trống".
      for (final name in [
        'Zero Dirs Unknown Files',
        'Unknown Dirs Zero Files',
      ]) {
        final moreButton = find.descendant(
          of: find.ancestor(
            of: find.text(name),
            matching: find.byType(KMediaCard),
          ),
          matching: byIconButton('Tùy chọn khác'),
        );
        await tester.tap(moreButton);
        await tester.pumpAndSettle();
        final menuHeader = find.byType(MenuHeaderView);
        expect(menuHeader, findsOneWidget);
        expect(
          find.descendant(of: menuHeader, matching: find.text('Trống')),
          findsNothing,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets('a folder page that meets a closed keyring says so', (
    tester,
  ) async {
    await pumpFolderCloudPage(
      tester,
      adapters: {
        'dav-1': FakeFolderBrowse(
          onLevel: (_, _, _) async => const Err(
            SourceError(
              SourceErrorKind.unreachable,
              loginStoreUnavailable: true,
            ),
          ),
        ),
      },
    );
    expect(find.text('Không mở được kho khoá của máy'), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
  });

  testWidgets(
    'a source locked while open keeps the folder for when it unlocks',
    (tester) async {
      final locked = ValueNotifier(false);
      addTearDown(locked.dispose);
      var calls = 0;
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          calls++;
          return Ok(
            folderId == null
                ? const FolderBrowsePage(
                    folders: [CloudFolder(id: 'Pop', name: 'Pop')],
                    files: [],
                  )
                : FolderBrowsePage(
                    folders: const [],
                    files: [webDavFile('dav-1', 'Pop/Halo.flac')],
                  ),
          );
        },
      );
      await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
        extraOverrides: [cloudLockOverride(locked)],
      );
      await tester.tap(find.text('Pop'));
      await tester.pumpAndSettle();
      expect(find.text('Halo'), findsOneWidget);

      locked.value = true;
      await tester.pumpAndSettle();
      expect(
        find.text('WebDAV cần Hilody Pro. Máy này đang không có Pro.'),
        findsOneWidget,
      );
      expect(find.text('Quản lý tài khoản (1)'), findsOneWidget);
      expect(find.text('Halo'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      // Back must not step up in the hidden folder.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      locked.value = false;
      await tester.pumpAndSettle();
      expect(find.text('Halo'), findsOneWidget);
      expect(find.textContaining('cần Hilody Pro'), findsNothing);
      expect(calls, 2);
    },
  );

  testWidgets('a page opened locked asks nothing until it unlocks', (
    tester,
  ) async {
    final locked = ValueNotifier(true);
    addTearDown(locked.dispose);
    var calls = 0;
    final browse = FakeFolderBrowse(
      onLevel: (folderId, pageToken, cancel) async {
        calls++;
        return Ok(
          FolderBrowsePage(
            folders: const [],
            files: [webDavFile('dav-1', 'Halo.flac')],
          ),
        );
      },
    );
    await pumpFolderCloudPage(
      tester,
      adapters: {'dav-1': browse},
      extraOverrides: [cloudLockOverride(locked)],
    );
    expect(
      find.text('WebDAV cần Hilody Pro. Máy này đang không có Pro.'),
      findsOneWidget,
    );
    expect(calls, 0);

    locked.value = false;
    await tester.pumpAndSettle();
    expect(find.text('Halo'), findsOneWidget);
  });

  for (final brokenBefore in [false, true]) {
    testWidgets(
      brokenBefore
          ? 'unlocking leaves an earlier failure to the user'
          : 'unlocking reloads a page the lock cut off',
      (tester) async {
        final locked = ValueNotifier(false);
        addTearDown(locked.dispose);
        final answer = Completer<Result<FolderBrowsePage, SourceError>>();
        var calls = 0;
        final browse = FakeFolderBrowse(
          onLevel: (folderId, pageToken, cancel) async {
            calls++;
            if (calls == 1) return answer.future;
            return Ok(
              FolderBrowsePage(
                folders: const [],
                files: [webDavFile('dav-1', 'Halo.flac')],
              ),
            );
          },
        );
        await pumpFolderCloudPage(
          tester,
          adapters: {'dav-1': browse},
          extraOverrides: [cloudLockOverride(locked)],
          settle: false,
        );
        const failure = Err<FolderBrowsePage, SourceError>(
          SourceError(SourceErrorKind.protocol),
        );
        if (brokenBefore) answer.complete(failure);
        await tester.pump();
        locked.value = true;
        await tester.pump();
        await tester.pump();
        if (!brokenBefore) answer.complete(failure);
        await tester.pump();
        await tester.pump();

        locked.value = false;
        await tester.pumpAndSettle();
        expect(calls, brokenBefore ? 1 : 2);
        expect(find.text('Halo'), brokenBefore ? findsNothing : findsOneWidget);
      },
    );
  }

  testWidgets('a folder stopped at the page limit says so and reads on', (
    tester,
  ) async {
    var calls = 0;
    final browse = FakeFolderBrowse(
      onLevel: (folderId, pageToken, cancel) async {
        calls++;
        return Ok(
          FolderBrowsePage(
            folders: const [],
            files: const [],
            nextPageToken: '$calls',
          ),
        );
      },
    );
    await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});
    expect(calls, 20);
    expect(find.textContaining('Chưa thấy gì'), findsOneWidget);
    expect(find.text('Thư mục này trống.'), findsNothing);

    await tester.tap(find.text('Tải tiếp'));
    await tester.pumpAndSettle();
    expect(calls, 40);
    expect(find.textContaining('Chưa thấy gì'), findsOneWidget);
  });

  testWidgets('scrolling to the end again reads on after the page limit', (
    tester,
  ) async {
    var calls = 0;
    final browse = FakeFolderBrowse(
      onLevel: (folderId, pageToken, cancel) async {
        calls++;
        return Ok(
          FolderBrowsePage(
            folders: const [],
            files: [
              if (calls == 1)
                for (var i = 0; i < 30; i++) webDavFile('dav-1', 'Song $i.mp3'),
            ],
            nextPageToken: '$calls',
          ),
        );
      },
    );
    await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});
    final list = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    // One page with songs, then twenty with nothing.
    expect(calls, 21);

    await tester.drag(list, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(calls, 41);
  });

  group('short pages in a tall window', () {
    CloudFolder dir(int i) => CloudFolder(id: 'dir-$i', name: 'Folder $i');
    FolderBrowsePage page(int i, {int last = 4}) => FolderBrowsePage(
      folders: [dir(i)],
      files: const [],
      nextPageToken: i < last ? 'p${i + 1}' : null,
    );
    int number(String? token) =>
        token == null ? 1 : int.parse(token.substring(1));

    testWidgets('pages are read one after another to the last', (tester) async {
      final tokens = <String?>[];
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          tokens.add(pageToken);
          final i = number(pageToken);
          // The third page brings nothing and still has a next one.
          return Ok(
            i == 3
                ? const FolderBrowsePage(
                    folders: [],
                    files: [],
                    nextPageToken: 'p4',
                  )
                : page(i),
          );
        },
      );
      await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});

      expect(tokens, [null, 'p2', 'p3', 'p4']);
      expect(find.text('Folder 4'), findsOneWidget);
      expect(find.text('Đang tải thêm…'), findsNothing);
    });

    for (final kind in [
      SourceErrorKind.unreachable,
      SourceErrorKind.rateLimited,
    ]) {
      testWidgets('a ${kind.name} page stops until the user retries', (
        tester,
      ) async {
        var fail = true;
        final tokens = <String?>[];
        final browse = FakeFolderBrowse(
          onLevel: (folderId, pageToken, cancel) async {
            tokens.add(pageToken);
            if (pageToken == 'p3' && fail) return Err(SourceError(kind));
            return Ok(page(number(pageToken)));
          },
        );
        await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(tokens, [null, 'p2', 'p3']);
        expect(find.text('Thử lại'), findsOneWidget);

        fail = false;
        await tester.tap(find.text('Thử lại'));
        await tester.pumpAndSettle();
        expect(tokens, [null, 'p2', 'p3', 'p3', 'p4']);
      });
    }

    testWidgets('a page in flight is asked once through resizes', (
      tester,
    ) async {
      final second = Completer<void>();
      final tokens = <String?>[];
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          tokens.add(pageToken);
          if (pageToken == 'p2') await second.future;
          return Ok(page(number(pageToken)));
        },
      );
      await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
        settle: false,
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      for (final height in [600.0, 1200.0]) {
        tester.view.physicalSize = Size(412, height);
        await tester.pump();
        await tester.pump();
      }
      expect(tokens, [null, 'p2']);

      second.complete();
      await tester.pumpAndSettle();
      expect(tokens, [null, 'p2', 'p3', 'p4']);
    });

    testWidgets('leaving the page stops the reading', (tester) async {
      final third = Completer<void>();
      final tokens = <String?>[];
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          tokens.add(pageToken);
          if (pageToken == 'p3') await third.future;
          return Ok(page(number(pageToken)));
        },
      );
      await pumpFolderCloudPage(
        tester,
        adapters: {'dav-1': browse},
        settle: false,
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tokens, [null, 'p2', 'p3']);

      await tester.pumpWidget(const SizedBox());
      third.complete();
      await tester.pumpAndSettle();
      expect(tokens, [null, 'p2', 'p3']);
    });

    testWidgets('a refresh that brings the same pages reads on again', (
      tester,
    ) async {
      final tokens = <String?>[];
      final browse = FakeFolderBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          tokens.add(pageToken);
          return Ok(page(number(pageToken), last: 2));
        },
      );
      await pumpFolderCloudPage(tester, adapters: {'dav-1': browse});
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pumpAndSettle();

      expect(tokens, [null, 'p2', null, 'p2']);
      expect(find.text('Folder 2'), findsOneWidget);
    });
  });

  group("a source's own words", () {
    for (final shell in [
      (name: 'mobile', w: 412.0),
      (name: 'desktop', w: 1300.0),
    ]) {
      for (final own in [true, false]) {
        testWidgets('empty and failed folder, own=$own, ${shell.name}', (
          tester,
        ) async {
          SourceError? failure;
          await pumpFolderCloudPage(
            tester,
            width: shell.w,
            textScale: 2,
            kind: own ? _worded() : null,
            adapters: {
              'dav-1': FakeFolderBrowse(
                onLevel: (folderId, _, _) async {
                  if (folderId == null) {
                    return const Ok(
                      FolderBrowsePage(
                        folders: [
                          CloudFolder(id: 'Empty', name: 'Empty'),
                          CloudFolder(id: 'Bad', name: 'Bad'),
                        ],
                        files: [],
                      ),
                    );
                  }
                  if (folderId == 'Bad') return Err(failure!);
                  return const Ok(FolderBrowsePage(folders: [], files: []));
                },
              ),
            },
          );
          await tester.tap(find.text('Empty'));
          await tester.pumpAndSettle();
          expect(
            find.text('No songs here'),
            own ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('Thư mục này trống.'),
            own ? findsNothing : findsOneWidget,
          );

          for (final kind in [
            SourceErrorKind.unreachable,
            SourceErrorKind.notFound,
          ]) {
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            failure = SourceError(kind);
            await tester.tap(find.text('Bad'));
            await tester.pumpAndSettle();
            final worded = own && kind != SourceErrorKind.notFound;
            expect(
              find.text('Cannot read Bad'),
              worded ? findsOneWidget : findsNothing,
            );
            expect(find.text('Thử lại'), findsOneWidget);
          }
        });
      }

      testWidgets('a limited next page counts down and reads on once, '
          '${shell.name}', (tester) async {
        var now = DateTime(2026);
        Future<void> wait(int seconds) async {
          now = now.add(Duration(seconds: seconds));
          await tester.pump(Duration(seconds: seconds));
          await tester.pump();
        }

        final browse = _limitedPages();
        await pumpFolderCloudPage(
          tester,
          width: shell.w,
          textScale: 2,
          kind: _worded(),
          adapters: {'dav-1': browse},
          extraOverrides: [onlineClockProvider.overrideWithValue(() => now)],
        );
        expect(_nextPages(browse), 1);
        expect(find.text('Limited for now'), findsOneWidget);
        expect(find.text('Thử lại sau 0:24'), findsOneWidget);
        // The footer stays quiet: one strip, one button.
        expect(find.byType(KInlineNotice), findsOneWidget);
        expect(find.text('Thử lại'), findsNothing);

        await wait(23);
        expect(_nextPages(browse), 1);
        await wait(1);
        expect(_nextPages(browse), 2);
        // Limited again: a new count, and no second retry by itself.
        await wait(24);
        await wait(60);
        expect(_nextPages(browse), 2);
        // At 200 % the strip scrolls to its button.
        await tester.ensureVisible(find.text('Thử lại'));
        await tester.pump();
        await tester.tap(find.text('Thử lại'));
        await tester.pump();
        expect(_nextPages(browse), 3);
      });
    }

    testWidgets('a pause over five minutes is waited out', (tester) async {
      final browse = _limitedPages(pause: const Duration(minutes: 10));
      await pumpFolderCloudPage(
        tester,
        kind: _worded(),
        adapters: {'dav-1': browse},
      );
      await tester.pump(const Duration(minutes: 5, seconds: 1));
      expect(_nextPages(browse), 1);
      await tester.pump(const Duration(minutes: 5));
      expect(_nextPages(browse), 2);
    });

    testWidgets('opening a folder drops the retry that was counting', (
      tester,
    ) async {
      final browse = _limitedPages();
      await pumpFolderCloudPage(
        tester,
        kind: _worded(),
        adapters: {'dav-1': browse},
      );
      await tester.tap(find.text('Pop'));
      await tester.pumpAndSettle();
      final before = browse.levelCalls.length;
      await tester.pump(const Duration(seconds: 24));
      expect(browse.levelCalls.length, before);
    });

    testWidgets('a limited scan keeps the common words, and gives way to a '
        'limited list', (tester) async {
      var busy = false;
      // A server takes a while: the page is drawn while it is asked.
      var asked = Completer<void>();
      Future<void> answer() async {
        await tester.pump();
        if (!asked.isCompleted) asked.complete();
        await tester.pump();
      }

      final browse = FakeFolderBrowse(
        onLevel: (_, _, _) async {
          if (busy) await (asked = Completer<void>()).future;
          return busy
              ? const Err(_limited)
              : const Ok(
                  FolderBrowsePage(
                    folders: [CloudFolder(id: 'Pop', name: 'Pop')],
                    files: [],
                    nextPageToken: null,
                  ),
                );
        },
      );
      final env = await pumpFolderCloudPage(
        tester,
        kind: _worded(),
        adapters: {'dav-1': browse},
        statuses: {'dav-1': const CloudSyncStatus(SyncPhase.rateLimited)},
      );
      expect(find.text('Nextcloud đang bận'), findsOneWidget);
      expect(find.text('Limited for now'), findsNothing);

      busy = true;
      unawaited(
        env.container
            .read(folderBrowseControllerProvider('webdav').notifier)
            .refresh(),
      );
      await answer();
      await tester.pumpAndSettle();
      expect(find.text('Nextcloud đang bận'), findsNothing);
      expect(find.text('Limited for now'), findsOneWidget);
      // The body was not rebuilt, so the retry comes once, not at every pause.
      final before = browse.levelCalls.length;
      // Second by second, so each state of the retry is drawn.
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(seconds: 1));
        await answer();
      }
      expect(browse.levelCalls.length, before + 1);
    });

    testWidgets('a search or a scan that changes state does not start the '
        'count again', (tester) async {
      var now = DateTime(2026);
      Future<void> wait(int seconds) async {
        now = now.add(Duration(seconds: seconds));
        await tester.pump(Duration(seconds: seconds));
        await tester.pump();
      }

      final browse = FakeFolderBrowse(
        onLevel: (_, _, _) async => Err(
          // One value per answer, as a source gives them.
          // ignore: prefer_const_constructors
          SourceError(
            SourceErrorKind.rateLimited,
            retryAfter: const Duration(seconds: 60),
          ),
        ),
      );
      final env = await pumpFolderCloudPage(
        tester,
        kind: _worded(),
        adapters: {'dav-1': browse},
        extraOverrides: [onlineClockProvider.overrideWithValue(() => now)],
      );
      await wait(40);
      env.sync.setStatus('dav-1', const CloudSyncStatus(SyncPhase.rateLimited));
      await tester.pump();
      await tester.pump();
      expect(find.text('Thử lại sau 0:20'), findsOneWidget);
      // Both limited: the header stays over the strip of the list.
      expect(find.byType(FolderRootRow), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'x');
      await tester.pump();
      expect(find.text('Limited for now'), findsNothing);
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      expect(find.text('Thử lại sau 0:20'), findsOneWidget);
      await wait(19);
      expect(browse.levelCalls, hasLength(1));
      await wait(1);
      expect(browse.levelCalls, hasLength(2));
    });

    for (final scrolled in [true, false]) {
      testWidgets('a complete list is read again by itself only at its top, '
          'scrolled=$scrolled', (tester) async {
        var busy = false;
        final browse = FakeFolderBrowse(
          onLevel: (_, page, _) async => busy
              ? const Err(_limited)
              : Ok(
                  FolderBrowsePage(
                    folders: [
                      for (var i = 0; i < 40; i++)
                        CloudFolder(id: '$page-$i', name: 'F $page $i'),
                    ],
                    files: const [],
                    nextPageToken: page == null ? 'p2' : null,
                  ),
                ),
        );
        final env = await pumpFolderCloudPage(
          tester,
          kind: _worded(),
          adapters: {'dav-1': browse},
        );
        final list = tester
            .state<ScrollableState>(find.byType(Scrollable).last)
            .position;
        list.jumpTo(list.maxScrollExtent);
        await tester.pumpAndSettle();
        list.jumpTo(scrolled ? list.maxScrollExtent : 0);
        busy = true;
        unawaited(
          env.container
              .read(folderBrowseControllerProvider('webdav').notifier)
              .refresh(),
        );
        await tester.pumpAndSettle();
        busy = false;
        final (at, before) = (list.pixels, browse.levelCalls.length);
        await tester.pump(const Duration(seconds: 25));
        await tester.pumpAndSettle();
        expect(browse.levelCalls, hasLength(before + (scrolled ? 0 : 1)));
        expect(list.pixels, at);
      });
    }

    testWidgets('each pause that a page read ends is followed by one more', (
      tester,
    ) async {
      var next = 0;
      final browse = FakeFolderBrowse(
        onLevel: (_, page, _) async {
          if (page != null && (++next).isOdd) return const Err(_limited);
          return Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'f$next', name: 'F $next')],
              files: const [],
              nextPageToken: next < 4 ? 'p$next' : null,
            ),
          );
        },
      );
      await pumpFolderCloudPage(
        tester,
        kind: _worded(),
        adapters: {'dav-1': browse},
      );
      for (final reads in [1, 3, 4]) {
        expect(next, reads);
        await tester.pump(const Duration(seconds: 25));
        await tester.pumpAndSettle();
      }
      expect(find.text('Limited for now'), findsNothing);
    });

    testWidgets('without a pause from the source nothing is counted', (
      tester,
    ) async {
      final browse = _limitedPages(pause: null);
      await pumpFolderCloudPage(
        tester,
        kind: _worded(),
        adapters: {'dav-1': browse},
      );
      expect(find.text('Limited for now'), findsOneWidget);
      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      expect(_nextPages(browse), 2);
    });

    for (final search in [true, false]) {
      testWidgets('the strip leaves room for the list, search=$search', (
        tester,
      ) async {
        for (final size in const [
          Size(360, 640),
          Size(640, 360),
          Size(800, 360),
        ]) {
          final rows = [const CloudFolder(id: 'Rock', name: 'Rock Classics')];
          Future<Result<FolderBrowsePage, SourceError>> read(String? page) =>
              Future.value(
                page == null
                    ? Ok(
                        FolderBrowsePage(
                          folders: rows,
                          files: const [],
                          nextPageToken: 'p2',
                        ),
                      )
                    : const Err(_limited),
              );
          await pumpFolderCloudPage(
            tester,
            width: size.width,
            height: size.height,
            textScale: 2,
            kind: _worded(),
            adapters: {
              'dav-1': FakeFolderBrowse(
                supportsServerSearch: true,
                onLevel: (_, page, _) => read(search ? null : page),
                onSearch: (_, page, _) => read(page),
              ),
            },
          );
          if (search) {
            await tester.enterText(find.byType(TextField), 'Rock');
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
          }
          expect(find.text('Limited for now'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: '$size');
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        }
      });
    }

    testWidgets('a limited search says so in the same words', (tester) async {
      var calls = 0;
      await pumpFolderCloudPage(
        tester,
        kind: _worded(),
        statuses: {'dav-1': const CloudSyncStatus(SyncPhase.rateLimited)},
        adapters: {
          'dav-1': FakeFolderBrowse(
            supportsServerSearch: true,
            onLevel: (_, _, _) async =>
                const Ok(FolderBrowsePage(folders: [], files: [])),
            onSearch: (_, pageToken, _) async {
              if (pageToken != null) {
                calls++;
                return const Err(_limited);
              }
              return const Ok(
                FolderBrowsePage(
                  folders: [CloudFolder(id: 'Rock', name: 'Rock Classics')],
                  files: [],
                  nextPageToken: 's2',
                ),
              );
            },
          ),
        },
      );
      await tester.enterText(find.byType(TextField), 'Rock');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.text('Rock Classics'), findsOneWidget);
      expect(find.byType(KInlineNotice), findsOneWidget);
      expect(find.text('Limited for now'), findsOneWidget);
      await tester.pump(const Duration(seconds: 24));
      await tester.pumpAndSettle();
      expect(calls, 2);
    });

    for (final place in ['folder', 'scan', 'search']) {
      testWidgets('a closed keyring offers to sign in again: $place', (
        tester,
      ) async {
        const closed = SourceError(
          SourceErrorKind.unreachable,
          loginStoreUnavailable: true,
        );
        final env = await pumpFolderCloudPage(
          tester,
          statuses: {
            if (place == 'scan')
              'dav-1': const CloudSyncStatus(SyncPhase.failed, error: closed),
          },
          adapters: {
            'dav-1': FakeFolderBrowse(
              supportsServerSearch: true,
              onLevel: (_, _, _) async => place == 'folder'
                  ? const Err(closed)
                  : const Ok(FolderBrowsePage(folders: [], files: [])),
              onSearch: (_, _, _) async => const Err(closed),
            ),
          },
        );
        if (place == 'search') {
          await tester.enterText(find.byType(TextField), 'Rock');
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Đăng nhập lại'));
        await tester.pumpAndSettle();
        expect(env.pushed.single, '/online/cloud/webdav/accounts/add');
        final filled = env.router.state.extra! as AccountPrefill;
        expect(
          (filled.kind, filled.address, filled.username),
          ('webdav', 'https://192.168.1.20/dav/dav-1', 'an'),
        );
      });
    }

    testWidgets('the account sheet shows the same line, or none', (
      tester,
    ) async {
      await pumpFolderCloudPage(
        tester,
        kind: _worded(),
        accounts: [
          (uid: 'dav-1', name: 'Nextcloud', libraryKeys: const []),
          (uid: 'dav-2', name: 'Second', libraryKeys: const []),
        ],
        adapters: {
          for (final uid in ['dav-1', 'dav-2'])
            uid: FakeFolderBrowse(
              onLevel: (_, _, _) async =>
                  const Ok(FolderBrowsePage(folders: [], files: [])),
            ),
        },
      );
      final blank = find.text('').evaluate().length;
      await tester.tap(find.byIcon(KIcons.personSettings));
      await tester.pumpAndSettle();
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('@a_bot'), findsOneWidget);
      expect(find.text(''), findsNWidgets(blank));
      expect(find.textContaining('192.168.1.20'), findsNothing);
    });

    testWidgets('the account row shows its own line, the address, or none', (
      tester,
    ) async {
      for (final (kind, uid, root, shown) in [
        (_worded(), 'dav-1', 'http://a.example', '@a_bot'),
        (_worded(), 'dav-2', 'http://a.example', null),
        (webdavKind, 'dav-1', 'http://a.example', 'http://a.example'),
        (webdavKind, 'dav-1', '', null),
      ]) {
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              extensionRegistryProvider.overrideWithValue(
                ExtensionRegistry()..addCloudSource(kind.entry),
              ),
              cloudStatusProvider(uid).overrideWithValue(
                const AsyncData(CloudSyncStatus(SyncPhase.idle)),
              ),
              cloudSongCountProvider(uid).overrideWithValue(const AsyncData(0)),
            ],
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              locale: const Locale('vi'),
              localizationsDelegates: [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: CloudAccountRow(
                  account: (
                    uid: uid,
                    kind: 'webdav',
                    name: 'Nextcloud',
                    root: root,
                    account: null,
                    addedAt: 0,
                    lastScanAt: null,
                  ),
                  onTap: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final subtitle = find.descendant(
          of: find.byType(CloudAccountRow),
          matching: find.byType(Text),
        );
        // The name, the status, and the line when there is one.
        expect(subtitle, findsNWidgets(shown == null ? 2 : 3));
        if (shown != null) expect(find.text(shown), findsOneWidget);
      }
    });
  });
}

/// The webdav kind with a root that lists the Library folders.
CloudKind _libraryRoot() {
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
      rootIsLibrary: true,
    ),
  );
}

/// Post [number] of the folder Pop, as a scan stores it; later numbers are
/// newer.
Future<void> _song(
  AppDatabase db,
  int sourceId,
  int number, {
  String status = TrackStatus.present,
}) => db
    .into(db.tracks)
    .insert(
      TracksCompanion.insert(
        uid: 'song-$number',
        sourceId: sourceId,
        locator: 'Pop/$number/Song $number.mp3',
        relPath: 'Pop/$number/Song $number.mp3',
        title: 'Tagged $number',
        titleSort: Value('tagged $number'),
        mtimeMs: Value(1000 + (number + 1) ~/ 2),
        tagsVersion: const Value(1),
        status: Value(status),
        missingSince: Value(status == TrackStatus.missing ? 1 : null),
        addedAt: 1,
        updatedAt: 1,
      ),
    );

/// What a scan that listed all of Pop leaves; [partial] = one cut short.
Future<void> _scanned(AppDatabase db, int sourceId, {bool partial = false}) =>
    (db.update(
      db.sourceMounts,
    )..where((m) => m.sourceId.equals(sourceId))).write(
      SourceMountsCompanion(
        scanCursor: Value(
          jsonEncode({
            ...ScanCursor(
              caps: const ScanCapabilities(
                listingMode: ListingMode.propfindDepth1,
                changeSignal: ChangeSignal.treeEtag,
                moveKey: MoveKey.fileId,
                childCounts: false,
                gzip: false,
                rangeReads: true,
              ),
              folders: {
                'Pop': FolderCursor(gen: 0, fullAt: DateTime.utc(2026)),
              },
            ).toJson(),
            if (partial) 'partial': ['Pop'],
          }),
        ),
      ),
    );

/// The source lists Pop with one song of its own, so what is on screen says
/// who was asked.
FakeFolderBrowse _popSource() => FakeFolderBrowse(
  onLevel: (folderId, pageToken, cancel) async => Ok(
    folderId == null
        ? const FolderBrowsePage(
            folders: [CloudFolder(id: 'Pop', name: 'Pop')],
            files: [],
          )
        : FolderBrowsePage(
            folders: const [],
            files: [webDavFile('dav-1', 'Pop/0/From the source.mp3')],
          ),
  ),
);

Future<FolderCloudEnv> _openPop(
  WidgetTester tester,
  FakeFolderBrowse browse,
  Future<void> Function(AppDatabase db, int sourceId) seed, {
  CloudKind? kind,
}) async {
  final env = await pumpFolderCloudPage(
    tester,
    adapters: {'dav-1': browse},
    accounts: [
      (uid: 'dav-1', name: 'Bot', libraryKeys: const ['Pop']),
    ],
    kind: kind ?? _libraryRoot(),
    seedDb: (db, ids) => seed(db, ids['dav-1']!),
  );
  await tester.tap(find.text('Pop'));
  await tester.pumpAndSettle();
  return env;
}

List<String> _folderAsks(FakeFolderBrowse browse) => [
  for (final call in browse.levelCalls)
    if (call.folderId != null) call.folderId!,
];

FolderBrowseState _state(FolderCloudEnv env) =>
    env.container.read(folderBrowseControllerProvider('webdav'));

FolderBrowseController _controllerOf(FolderCloudEnv env) =>
    env.container.read(folderBrowseControllerProvider('webdav').notifier);

void _scannedFolderTests() {
  testWidgets('a folder scanned whole lists the Library, newest first', (
    tester,
  ) async {
    final browse = _popSource();
    final env = await _openPop(tester, browse, (db, id) async {
      await _scanned(db, id);
      // 9 and 10 share their second, and as text 9 comes after 10.
      for (final n in [2, 10, 9, 11]) {
        await _song(db, id, n);
      }
      await _song(db, id, 12, status: TrackStatus.missing);
      await _song(db, id, 1, status: TrackStatus.remote);
    });

    expect(_folderAsks(browse), isEmpty);
    expect(
      [for (final f in _state(env).files) f.title],
      ['Tagged 11', 'Tagged 10', 'Tagged 9', 'Tagged 2', 'Tagged 1'],
    );
    // What "add to queue" of the folder walks.
    final listed = await env.container
        .read(folderBrowseServiceProvider('webdav'))
        .listPage('dav-1', folderId: 'Pop', cancel: CancelToken());
    expect((listed as BrowseItems<FolderBrowsePage>).value.files, hasLength(5));
    expect(_folderAsks(browse), isEmpty);
  });

  for (final (name, partial, own) in [
    ('that no scan listed', null, true),
    ('whose scan was cut short', true, true),
    ('of a source without a Library root', false, false),
  ]) {
    testWidgets('a folder $name is asked of the source', (tester) async {
      final browse = _popSource();
      await _openPop(tester, browse, (db, id) async {
        if (partial != null) await _scanned(db, id, partial: partial);
        await _song(db, id, 1);
      }, kind: own ? null : webdavKind);

      expect(_folderAsks(browse), ['Pop']);
      expect(find.text('Tagged 1'), findsNothing);
    });
  }

  testWidgets('a long folder is read a page at a time', (tester) async {
    final browse = _popSource();
    final env = await _openPop(tester, browse, (db, id) async {
      await _scanned(db, id);
      for (var n = 1; n <= 450; n++) {
        await _song(db, id, n);
      }
    });

    expect(_state(env).files, hasLength(200));
    await _controllerOf(env).loadMore();
    await _controllerOf(env).loadMore();
    await tester.pumpAndSettle();

    expect(
      [for (final f in _state(env).files) f.title],
      [for (var n = 450; n > 0; n--) 'Tagged $n'],
    );
    expect(_state(env).hasMore, isFalse);
    expect(_folderAsks(browse), isEmpty);
  });

  testWidgets(
    'pull to refresh scans the folder and keeps the rows and the place',
    (tester) async {
      final browse = _popSource();
      final env = await _openPop(tester, browse, (db, id) async {
        await _scanned(db, id);
        for (var n = 1; n <= 250; n++) {
          await _song(db, id, n);
        }
      });
      await _controllerOf(env).loadMore();
      await tester.pumpAndSettle();
      tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!
          .jumpTo(5000);
      await tester.pumpAndSettle();
      // Some row well inside the view.
      final title = _state(env).files[(5000 / _rowExtent(tester)).ceil() + 1];
      final before = tester.getTopLeft(find.text(title.title)).dy;

      // The scan lists two new posts and is cut short after them.
      env.sync.onTrigger = (_) async {
        await _scanned(env.db, env.sourceIds['dav-1']!, partial: true);
        await _song(env.db, env.sourceIds['dav-1']!, 251);
        await _song(env.db, env.sourceIds['dav-1']!, 252);
      };
      await _controllerOf(env).refresh();
      await tester.pumpAndSettle();

      expect(env.sync.triggers.single.keys, {'Pop'});
      expect(_state(env).files, hasLength(252));
      expect(tester.getTopLeft(find.text(title.title)).dy, before);
      expect(_folderAsks(browse), isEmpty);
    },
  );

  testWidgets('a folder added again is asked of the source until scanned', (
    tester,
  ) async {
    final browse = _popSource();
    final env = await _openPop(tester, browse, (db, id) async {
      await _scanned(db, id);
      await _song(db, id, 1);
    });
    expect(find.text('Tagged 1'), findsOneWidget);
    await _controllerOf(env).back();
    await tester.pumpAndSettle();

    await env.repo.removeLibraryFolder('dav-1', 'Pop');
    await tester.pumpAndSettle();
    await env.repo.addLibraryFolder('dav-1', 'Pop');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pop'));
    await tester.pumpAndSettle();

    expect(find.text('From the source'), findsOneWidget);
    expect(_folderAsks(browse), ['Pop']);
  });

  testWidgets('pull to refresh does not wait for the tags to be read', (
    tester,
  ) async {
    final env = await _openPop(tester, _popSource(), (db, id) async {
      await _scanned(db, id);
      await _song(db, id, 1);
    });
    final tags = Completer<void>();
    env.sync.onTrigger = (uid) async {
      env.sync.setStatus(uid, const CloudSyncStatus(SyncPhase.listing));
      await _song(env.db, env.sourceIds[uid]!, 2);
      env.sync.setStatus(uid, const CloudSyncStatus(SyncPhase.enriching));
      await tags.future;
    };
    var ended = false;
    unawaited(_controllerOf(env).refresh().then((_) => ended = true));
    await tester.pumpAndSettle();

    expect(ended, isTrue);
    expect(find.text('Tagged 2'), findsOneWidget);
    tags.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a scan that ends shows its songs in the open list', (
    tester,
  ) async {
    final browse = _popSource();
    final env = await _openPop(tester, browse, (db, id) async {
      await _scanned(db, id);
      await _song(db, id, 1);
    });

    env.sync.setStatus('dav-1', const CloudSyncStatus(SyncPhase.listing));
    await tester.pump();
    await _song(env.db, env.sourceIds['dav-1']!, 2);
    env.sync.setStatus('dav-1', const CloudSyncStatus(SyncPhase.idle));
    await tester.pumpAndSettle();

    expect(find.text('Tagged 2'), findsOneWidget);
    expect(_folderAsks(browse), isEmpty);
  });

  testWidgets('a scan that fails leaves the rows under its notice', (
    tester,
  ) async {
    final browse = _popSource();
    final env = await _openPop(tester, browse, (db, id) async {
      await _scanned(db, id);
      await _song(db, id, 1);
    });

    env.sync.setStatus(
      'dav-1',
      const CloudSyncStatus(
        SyncPhase.failed,
        error: SourceError(SourceErrorKind.offline),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tagged 1'), findsOneWidget);
    expect(find.byType(KInlineNotice), findsOneWidget);
    expect(find.byType(CloudUnreachableView), findsNothing);
  });
}

double _rowExtent(WidgetTester tester) => KMediaCard.extentOf(
  MediaQuery.textScalerOf(tester.element(find.byType(CustomScrollView))),
);

/// A list that is read again: the first page is empty, and [then] answers for
/// the rest.
void _emptyFirstPageTests() {
  for (final (name, then, kept) in [
    (
      'is limited',
      (int page) => const Err<FolderBrowsePage, SourceError>(_limited),
      true,
    ),
    (
      'fails',
      (int page) => const Err<FolderBrowsePage, SourceError>(
        SourceError(SourceErrorKind.protocol),
      ),
      true,
    ),
    (
      'throws',
      (int page) => throw const FormatException('not an answer of the source'),
      true,
    ),
    (
      'goes offline',
      (int page) => const Err<FolderBrowsePage, SourceError>(
        SourceError(SourceErrorKind.offline),
      ),
      true,
    ),
    (
      'stays empty to the page limit',
      (int page) => Ok<FolderBrowsePage, SourceError>(
        FolderBrowsePage(
          folders: const [],
          files: const [],
          nextPageToken: 'p${page + 1}',
        ),
      ),
      true,
    ),
    (
      'is the end',
      (int page) => const Ok<FolderBrowsePage, SourceError>(
        FolderBrowsePage(folders: [], files: []),
      ),
      false,
    ),
  ]) {
    testWidgets('a refresh with an empty first page whose next page $name', (
      tester,
    ) async {
      var again = false;
      var page = 1;
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {
          'dav-1': FakeFolderBrowse(
            onLevel: (folderId, pageToken, cancel) async {
              if (!again) {
                return Ok(
                  FolderBrowsePage(
                    folders: const [],
                    files: [webDavFile('dav-1', 'Halo.mp3')],
                  ),
                );
              }
              if (pageToken == null) {
                return const Ok(
                  FolderBrowsePage(folders: [], files: [], nextPageToken: 'p1'),
                );
              }
              return then(page++);
            },
          ),
        },
      );
      again = true;
      await _controllerOf(env).refresh();
      await tester.pumpAndSettle();

      expect(find.text('Halo'), kept ? findsOneWidget : findsNothing);
      expect(_state(env).files, hasLength(kept ? 1 : 0));
    });
  }

  testWidgets('the notice over kept rows retries a complete list', (
    tester,
  ) async {
    var fail = false;
    var firstPages = 0;
    final env = await pumpFolderCloudPage(
      tester,
      adapters: {
        'dav-1': FakeFolderBrowse(
          onLevel: (folderId, pageToken, cancel) async {
            if (pageToken == null) firstPages++;
            if (fail && pageToken != null) {
              return const Err(SourceError(SourceErrorKind.protocol));
            }
            return Ok(
              FolderBrowsePage(
                folders: const [],
                files: fail ? [] : [webDavFile('dav-1', 'Halo.mp3')],
                nextPageToken: fail ? 'p1' : null,
              ),
            );
          },
        ),
      },
    );
    fail = true;
    await _controllerOf(env).refresh();
    await tester.pumpAndSettle();
    fail = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();

    expect(firstPages, 3);
    expect(_state(env).error, isNull);
  });
}

void _failedReadTests() {
  for (final (kind, kept) in [
    (SourceErrorKind.offline, true),
    (SourceErrorKind.unreachable, true),
    (SourceErrorKind.timeout, true),
    (SourceErrorKind.authFailed, false),
    (SourceErrorKind.notFound, false),
  ]) {
    testWidgets('a read again that meets ${kind.name}', (tester) async {
      var down = false;
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {
          'dav-1': FakeFolderBrowse(
            onLevel: (folderId, pageToken, cancel) async {
              if (down) return Err(SourceError(kind));
              if (pageToken != null) {
                return const Err(SourceError(SourceErrorKind.protocol));
              }
              return Ok(
                FolderBrowsePage(
                  folders: const [],
                  files: [webDavFile('dav-1', 'Halo.mp3')],
                  nextPageToken: 'p2',
                ),
              );
            },
          ),
        },
      );
      down = true;
      await _controllerOf(env).refresh();
      await tester.pumpAndSettle();

      expect(find.text('Halo'), kept ? findsOneWidget : findsNothing);
      expect(_state(env).files, hasLength(kept ? 1 : 0));
      expect(_state(env).nextPageToken, kept ? 'p2' : null);
      expect(
        find.byType(CloudNeedsLoginView),
        kind == SourceErrorKind.authFailed ? findsOneWidget : findsNothing,
      );
    });
  }

  for (final inFolder in [false, true]) {
    testWidgets('an account that answers again reads its empty '
        '${inFolder ? 'folder' : 'root'}', (tester) async {
      var down = true;
      final env = await pumpFolderCloudPage(
        tester,
        adapters: {
          'dav-1': FakeFolderBrowse(
            onLevel: (folderId, pageToken, cancel) async {
              if (inFolder && folderId == null) {
                return const Ok(
                  FolderBrowsePage(
                    folders: [CloudFolder(id: 'pop', name: 'Pop')],
                    files: [],
                  ),
                );
              }
              if (down) {
                return const Err(SourceError(SourceErrorKind.unreachable));
              }
              return Ok(
                FolderBrowsePage(
                  folders: const [],
                  files: [webDavFile('dav-1', 'Halo.mp3')],
                ),
              );
            },
          ),
        },
      );
      if (inFolder) {
        await tester.tap(find.text('Pop'));
        await tester.pumpAndSettle();
      }
      env.sync.setStatus(
        'dav-1',
        const CloudSyncStatus(
          SyncPhase.failed,
          error: SourceError(SourceErrorKind.unreachable),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Halo'), findsNothing);

      down = false;
      env.sync.setStatus('dav-1', const CloudSyncStatus(SyncPhase.idle));
      await tester.pumpAndSettle();
      expect(find.text('Halo'), findsOneWidget);
    });
  }

  testWidgets('a failed account leaves the folder and the search results', (
    tester,
  ) async {
    final env = await pumpFolderCloudPage(
      tester,
      adapters: {'dav-1': _popSource()},
    );
    await tester.tap(find.text('Pop'));
    await tester.pumpAndSettle();

    env.sync.setStatus(
      'dav-1',
      const CloudSyncStatus(
        SyncPhase.failed,
        error: SourceError(SourceErrorKind.unreachable),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('From the source'), findsOneWidget);
    expect(find.byType(KInlineNotice), findsOneWidget);
    expect(find.byType(CloudUnreachableView), findsNothing);

    for (final query in ['source', '']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('From the source'), findsOneWidget);
      expect(find.byType(AccountStatusBand), findsOneWidget);
      expect(find.byType(CloudUnreachableView), findsNothing);
    }
  });
}

CloudKind _worded() {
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
      folderEmptyText: (_) => (title: 'No songs here', message: 'Only audio.'),
      folderErrorText: (_, {required uid, required folderId, required error}) =>
          error.kind == SourceErrorKind.notFound
          ? null
          : (title: 'Cannot read $folderId', message: 'For $uid.'),
      busyTexts: (_) => (title: 'Limited for now', message: _busyMessage),
      accountDetail: (_, uid) => uid == 'dav-1' ? '@a_bot' : null,
    ),
  );
}

/// As long as a real one: at large text the strip outgrows a low window.
const _busyMessage =
    'The list stops at what was read. It goes on when the pause is over.';

const _limited = SourceError(
  SourceErrorKind.rateLimited,
  retryAfter: Duration(seconds: 24),
);

/// A root whose second page is limited; [pause] is what the source asks.
FakeFolderBrowse _limitedPages({
  Duration? pause = const Duration(seconds: 24),
}) => FakeFolderBrowse(
  onLevel: (folderId, pageToken, cancel) async => folderId != null
      ? const Ok(FolderBrowsePage(folders: [], files: []))
      : pageToken == null
      ? const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'Pop', name: 'Pop')],
            files: [],
            nextPageToken: 'p2',
          ),
        )
      : Err(SourceError(SourceErrorKind.rateLimited, retryAfter: pause)),
);

int _nextPages(FakeFolderBrowse browse) =>
    browse.levelCalls.where((c) => c.pageToken == 'p2').length;
