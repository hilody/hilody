import 'dart:io';
import 'dart:typed_data';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/path/posix_path.dart';
import '../../../../foundation/result.dart';
import '../../../../storage/domain/cloud/remote_entry.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../../storage/domain/cloud/storage_provider.dart';
import '../../../domain/cloud/range_tags/tag_budget.dart';
import '../webdav/webdav_sidecars.dart';

typedef ExtractFolderCover = Future<String?> Function(
  String path, {
  required bool sidecars,
});

/// Thrown when a folder sidecar already failed earlier in this pass so callers
/// leave affected tracks pending without counting the same server error again.
final class FolderCoverSkipped implements Exception {
  const FolderCoverSkipped();
}

/// Keep one pass per account scan so folders spanning batches share a key.
final class FolderCoverPass {
  FolderCoverPass(this.index, this.extract, {this.limit = 32 * 1024 * 1024});
  final WebDavSidecars index;
  final ExtractFolderCover extract;
  final int limit;
  final keys = <String, String?>{};
  final _failedSidecars = <String>{};

  Future<void> visit(
    StorageProvider source,
    RemoteEntry track,
    File file,
    TagRange? picture,
    Future<Uint8List> Function(TagRange) read,
    CancelToken cancel,
  ) async {
    final folder = folderKeyOf(track.locator);
    if (keys.containsKey(folder)) return;
    final sidecar = index.cover(track.locator, limit);
    var external = false;
    if (sidecar != null) {
      if (_failedSidecars.contains(sidecar.locator)) {
        throw const FolderCoverSkipped();
      }
      final result = await source.fetchCover(sidecar.locator, cancel: cancel);
      switch (result) {
        case Ok(:final value):
          if (value != null && value.length <= limit) {
            final ext = fileExtensionOf(sidecar.locator);
            if (!const {'jpg', 'jpeg', 'png'}.contains(ext)) {
              throw const FormatException();
            }
            await File('${file.parent.path}/cover.$ext').writeAsBytes(value);
            external = true;
          }
        case Err(:final error):
          if (error.kind != SourceErrorKind.notFound) {
            final status = error.statusCode;
            if (error.kind == SourceErrorKind.protocol ||
                status == 403 ||
                (status != null && status >= 500 && status < 600)) {
              _failedSidecars.add(sidecar.locator);
            }
            throw error;
          }
      }
    }
    if (!external &&
        picture != null &&
        picture.length > 0 &&
        picture.length <= limit) {
      final bytes = await read(picture);
      final handle = await file.open(mode: FileMode.append);
      try {
        await handle.setPosition(picture.start);
        await handle.writeFrom(bytes);
      } finally {
        await handle.close();
      }
    }
    if (cancel.isCancelled) throw const SourceError(SourceErrorKind.cancelled);
    keys[folder] = await extract(file.path, sidecars: true);
  }
}
