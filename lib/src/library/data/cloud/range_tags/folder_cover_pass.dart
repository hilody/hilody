import 'dart:io';
import 'dart:typed_data';

import '../../../../foundation/async/cancel_token.dart';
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

/// Keep one pass per account scan so folders spanning batches share a key.
final class FolderCoverPass {
  FolderCoverPass(this.index, this.extract, {this.limit = 32 * 1024 * 1024});
  final WebDavSidecars index;
  final ExtractFolderCover extract;
  final int limit;
  final keys = <String, String?>{};

  Future<void> visit(
    StorageProvider source,
    RemoteEntry track,
    File file,
    TagRange? picture,
    Future<Uint8List> Function(TagRange) read,
    CancelToken cancel,
  ) async {
    final folder = davDirectory(track.locator);
    if (keys.containsKey(folder)) return;
    final sidecar = index.cover(track.locator, limit);
    var external = false;
    if (sidecar != null) {
      final result = await source.fetchCover(sidecar.locator, cancel: cancel);
      switch (result) {
        case Ok(:final value):
          if (value != null && value.length <= limit) {
            final ext = sidecar.locator.split('.').last.toLowerCase();
            if (!const {'jpg', 'jpeg', 'png'}.contains(ext)) {
              throw const FormatException();
            }
            await File('${file.parent.path}/cover.$ext').writeAsBytes(value);
            external = true;
          }
        case Err(:final error):
          if (error.kind != SourceErrorKind.notFound) throw error;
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
