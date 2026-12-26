import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../domain/cloud/browse/browse_result.dart';
import 'folder_browse_service.dart';

/// Every song under [folderId] in tree order (the folders of a level before its
/// files, as listed), each locator once. Stops as soon as there are more than
/// [max]. Anything but [BrowseItems] means nothing may be kept.
Future<BrowseResult<List<CloudSongItem>>> walkFolderSongs(
  FolderBrowseService service,
  String accountUid,
  String folderId, {
  required int max,
  required CancelToken cancel,
}) async {
  final songs = <String, CloudSongItem>{};
  final seen = <String>{folderId};

  /// Null to go on.
  Future<BrowseResult<List<CloudSongItem>>?> walk(String id) async {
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
          folders.addAll([for (final f in value.folders) f.id]);
          files.addAll(value.files);
          token = value.nextPageToken;
        case BrowseOffline():
          return const BrowseOffline();
        case BrowseFailure(:final error):
          return BrowseFailure(error);
      }
    } while (token != null && tokens.add(token) && files.length <= max);
    for (final folder in folders) {
      if (!seen.add(folder)) continue;
      if (await walk(folder) case final stopped?) return stopped;
      if (songs.length > max) return null;
    }
    for (final file in files) {
      songs.putIfAbsent(file.locator, () => file);
      if (songs.length > max) break;
    }
    return null;
  }

  return await walk(folderId) ?? BrowseItems(songs.values.toList());
}
