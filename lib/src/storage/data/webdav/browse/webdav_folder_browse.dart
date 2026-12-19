import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/path/posix_path.dart';
import '../../../../foundation/result.dart';
import '../../../domain/cloud/browse/browse_page.dart';
import '../../../domain/cloud/browse/cloud_cards.dart';
import '../../../domain/cloud/browse/folder_cloud_browse.dart';
import '../../../domain/cloud/cloud_folder.dart';
import '../../../domain/cloud/remote_entry.dart';
import '../../../domain/cloud/remote_revision.dart';
import '../../../domain/cloud/source_error.dart';
import '../../../domain/net/source_priority.dart';
import '../propfind_parser.dart';
import '../webdav_depth1.dart';
import '../webdav_provider.dart';

const _maxBrowseSidecarCoverBytes = 32 * 1024 * 1024;

RemoteEntry? _matchSidecarCover(
  Map<String, RemoteEntry> siblings,
  String stem,
) {
  for (final name in [stem, 'cover', 'folder', 'front']) {
    for (final ext in const ['jpg', 'jpeg', 'png']) {
      final entry = siblings['$name.$ext'];
      if (entry != null && (entry.size ?? 0) <= _maxBrowseSidecarCoverBytes) {
        return entry;
      }
    }
  }
  return null;
}

Future<Result<T, SourceError>> _result<T>(Future<T> Function() run) async {
  try {
    return Ok(await run());
  } on SourceError catch (e) {
    return Err(e);
  } on FormatException {
    return const Err(SourceError(SourceErrorKind.protocol));
  }
}

int _compareName(String a, String b) {
  final lower = a.toLowerCase().compareTo(b.toLowerCase());
  return lower != 0 ? lower : a.compareTo(b);
}

/// WebDAV implementation of [FolderCloudBrowse].
final class WebDavFolderBrowse implements FolderCloudBrowse {
  const WebDavFolderBrowse(this._provider, {this.accountUid = ''});

  final WebDavProvider _provider;
  final String accountUid;

  @override
  bool get supportsServerSearch => false;

  @override
  Future<Result<FolderBrowsePage, SourceError>> level(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) => _result(() async {
    final page = await webDavDepth1(
      _provider.client,
      folderId ?? '',
      null,
      cancel,
      priority: SourcePriority.interactive,
      deadline: cloudBrowseRequestDeadline,
    );
    if (!page.complete) throw invalidDav;
    final folders = <CloudFolder>[];
    final audioItems = <DavItem>[];
    final sidecars = <String, RemoteEntry>{};
    for (final item in page.children) {
      if (!scanKey(item.key)) continue;
      if (item.folder) {
        folders.add(
          CloudFolder(
            id: item.key,
            name: item.entry.name,
            folderCount: item.folderCount,
            fileCount: item.fileCount,
          ),
        );
      } else if (audioKey(item.key)) {
        audioItems.add(item);
      } else if (RegExp(
        r'\.(lrc|jpg|jpeg|png)$',
        caseSensitive: false,
      ).hasMatch(item.key)) {
        sidecars[item.entry.name.toLowerCase()] = item.entry;
      }
    }
    final files = <CloudSongItem>[
      for (final item in audioItems)
        () {
          final stem = fileStemOf(item.key).toLowerCase();
          final lrc = sidecars['$stem.lrc'];
          final cover = _matchSidecarCover(sidecars, stem);
          return CloudSongItem(
            accountUid: accountUid,
            locator: item.key,
            relPath: item.key,
            revision: encodeRemoteRevision(item.entry),
            sizeBytes: item.entry.size,
            lrcLocator: lrc?.locator,
            lrcRevision: lrc == null ? null : encodeRemoteRevision(lrc),
            coverLocator: cover?.locator,
            coverRevision: cover == null ? null : encodeRemoteRevision(cover),
          );
        }(),
    ];
    folders.sort((a, b) => _compareName(a.name, b.name));
    files.sort(
      (a, b) =>
          _compareName(a.relPath.split('/').last, b.relPath.split('/').last),
    );
    return FolderBrowsePage(folders: folders, files: files);
  });

  @override
  Future<Result<FolderBrowsePage, SourceError>> searchFolders(
    String query, {
    String? pageToken,
    required CancelToken cancel,
  }) => throw UnsupportedError('WebDAV does not support server search');
}
