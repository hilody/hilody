import 'dart:convert';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/result.dart';
import '../../../domain/cloud/browse/browse_page.dart';
import '../../../domain/cloud/browse/cloud_cards.dart';
import '../../../domain/cloud/browse/folder_cloud_browse.dart';
import '../../../domain/cloud/cloud_folder.dart';
import '../../../domain/cloud/remote_entry.dart';
import '../../../domain/cloud/source_error.dart';
import '../../../domain/net/source_priority.dart';
import '../propfind_parser.dart';
import '../webdav_depth1.dart';
import '../webdav_provider.dart';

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

/// Computes the same revision fingerprint as the library scanner's remoteRevision.
String webDavEntryRevision(RemoteEntry entry) => jsonEncode([
  entry.fileId,
  entry.size,
  entry.etag,
  entry.modifiedAt?.millisecondsSinceEpoch,
]);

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
    );
    if (!page.complete) throw invalidDav;
    final folders = <CloudFolder>[];
    final files = <CloudSongItem>[];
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
        files.add(
          CloudSongItem(
            accountUid: accountUid,
            locator: item.key,
            relPath: item.key,
            revision: webDavEntryRevision(item.entry),
            sizeBytes: item.entry.size,
          ),
        );
      }
    }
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
