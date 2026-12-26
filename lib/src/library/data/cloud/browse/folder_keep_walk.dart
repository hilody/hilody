import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../domain/cloud/browse/browse_result.dart';
import 'folder_browse_service.dart';

/// Deepest level read under the chosen folder, as a WebDAV scan.
const _maxDepth = 32;

/// Most folders read under the chosen one.
const _maxFolders = 1000;

/// Every song under [folderId] in tree order (the folders of a level before its
/// files, as listed), each locator once. Stops at the first page that brings
/// more than [max] songs, and then holds more than [max]. Null items: the tree
/// is deeper than 32 levels or has more than 1,000 folders. Anything but
/// [BrowseItems] with at most [max] songs means nothing may be kept.
Future<BrowseResult<List<CloudSongItem>?>> walkFolderSongs(
  FolderBrowseService service,
  String accountUid,
  String folderId, {
  required int max,
  required CancelToken cancel,
}) async {
  final songs = <String, CloudSongItem>{};
  final listed = <String, CloudSongItem>{};
  final known = <String>{folderId};
  final seen = <String>{folderId};

  /// Null to go on.
  Future<BrowseResult<List<CloudSongItem>?>?> walk(String id, int depth) async {
    if (depth > _maxDepth) return const BrowseItems(null);
    final folders = <String>[];
    final files = <CloudSongItem>[];
    final tokens = <String>{};
    String? token;
    do {
      final result = await service.listPage(
        accountUid,
        folderId: id,
        pageToken: token,
        cancel: cancel,
      );
      switch (result) {
        case BrowseItems(:final value):
          for (final file in value.files) {
            files.add(file);
            listed.putIfAbsent(file.locator, () => file);
          }
          if (listed.length > max) return BrowseItems(listed.values.toList());
          for (final folder in value.folders) {
            folders.add(folder.id);
            known.add(folder.id);
          }
          if (known.length - 1 > _maxFolders) return const BrowseItems(null);
          token = value.nextPageToken;
        case BrowseOffline():
          return const BrowseOffline();
        case BrowseFailure(:final error):
          return BrowseFailure(error);
      }
    } while (token != null && tokens.add(token));
    for (final folder in folders) {
      if (!seen.add(folder)) continue;
      if (await walk(folder, depth + 1) case final stopped?) return stopped;
    }
    for (final file in files) {
      songs.putIfAbsent(file.locator, () => file);
    }
    return null;
  }

  return await walk(folderId, 0) ?? BrowseItems(songs.values.toList());
}
