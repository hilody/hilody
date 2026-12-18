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

/// Planner-identified embedded picture bytes for one track, including any
/// unfetched ranges ([gaps]) and a cheap fingerprint ([signature]) computed
/// from picture lengths and already-fetched prefix bytes.
typedef EmbeddedPicture = ({
  int totalLength,
  List<TagRange> gaps,
  String signature,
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
  final trackKeys = <String, String?>{};
  final _folderSignatures = <String, String?>{};
  final _bySignature = <String, Map<String, String?>>{};
  final _sidecarKeys = <String, String?>{};
  final _failedSidecars = <String>{};

  String? coverFor(String locator) => trackKeys.containsKey(locator)
      ? trackKeys[locator]
      : keys[folderKeyOf(locator)];

  Future<void> visit(
    StorageProvider source,
    RemoteEntry track,
    File file,
    EmbeddedPicture? picture,
    Future<Uint8List> Function(TagRange) read,
    CancelToken cancel,
  ) async {
    final folder = folderKeyOf(track.locator);
    final hasFolder = keys.containsKey(folder);
    final sig = picture?.signature;

    if (hasFolder) {
      if (picture == null) {
        if (_folderSignatures[folder] != null) {
          final sidecarKey = await _extractSidecar(source, track, file, cancel);
          if (sidecarKey != null) {
            trackKeys[track.locator] = sidecarKey;
          }
        }
        return;
      }
      if (sig == _folderSignatures[folder]) return;
      final known = _bySignature[folder];
      if (known != null && known.containsKey(sig)) {
        trackKeys[track.locator] = known[sig];
        return;
      }
      if (picture.totalLength <= 0 || picture.totalLength > limit) {
        if (_folderSignatures[folder] != null) {
          final sidecarKey = await _extractSidecar(source, track, file, cancel);
          if (sidecarKey != null) {
            trackKeys[track.locator] = sidecarKey;
          }
        }
        return;
      }
      final key = await _extractEmbedded(file, picture, read, cancel);
      final resolved =
          key ??
          (_folderSignatures[folder] != null
              ? await _extractSidecar(source, track, file, cancel) ??
                    keys[folder]
              : keys[folder]);
      (_bySignature[folder] ??= {})[sig!] = resolved;
      trackKeys[track.locator] = resolved;
      return;
    }

    // Embedded picture first (matches local cover order, even when a folder
    // sidecar exists). Never extract embedded art from an unfetched gap.
    if (picture != null) {
      if (picture.totalLength > 0 && picture.totalLength <= limit) {
        final key = await _extractEmbedded(file, picture, read, cancel);
        if (key != null) {
          keys[folder] = key;
          _folderSignatures[folder] = sig;
          (_bySignature[folder] ??= {})[sig!] = key;
          return;
        }
      }
      keys[folder] = await _extractSidecar(source, track, file, cancel);
      _folderSignatures[folder] = null;
      return;
    }

    final sidecar = index.cover(track.locator, limit);
    if (sidecar != null) {
      await _downloadSidecar(source, sidecar, file, cancel);
    }
    if (cancel.isCancelled) throw const SourceError(SourceErrorKind.cancelled);
    keys[folder] = await extract(file.path, sidecars: true);
    _folderSignatures[folder] = null;
  }

  Future<String?> _extractEmbedded(
    File file,
    EmbeddedPicture picture,
    Future<Uint8List> Function(TagRange) read,
    CancelToken cancel,
  ) async {
    for (final gap in picture.gaps) {
      if (gap.length <= 0) continue;
      final bytes = await read(gap);
      if (bytes.length != gap.length) {
        throw const SourceError(SourceErrorKind.protocol);
      }
      final handle = await file.open(mode: FileMode.append);
      try {
        await handle.setPosition(gap.start);
        await handle.writeFrom(bytes);
      } finally {
        await handle.close();
      }
    }
    if (cancel.isCancelled) throw const SourceError(SourceErrorKind.cancelled);
    return extract(file.path, sidecars: false);
  }

  Future<String?> _extractSidecar(
    StorageProvider source,
    RemoteEntry track,
    File file,
    CancelToken cancel,
  ) async {
    final sidecar = index.cover(track.locator, limit);
    if (sidecar == null) return null;
    if (_sidecarKeys.containsKey(sidecar.locator)) {
      return _sidecarKeys[sidecar.locator];
    }
    final downloaded = await _downloadSidecar(source, sidecar, file, cancel);
    if (!downloaded) {
      _sidecarKeys[sidecar.locator] = null;
      return null;
    }
    if (cancel.isCancelled) throw const SourceError(SourceErrorKind.cancelled);
    // An empty .dff placeholder (no tags in native cover extraction) lets
    // sidecar extraction run without reading any zero-filled audio mirror.
    final placeholder = await File('${file.parent.path}/__hilody_sidecar__.dff')
        .create();
    final key = await extract(placeholder.path, sidecars: true);
    _sidecarKeys[sidecar.locator] = key;
    return key;
  }

  Future<bool> _downloadSidecar(
    StorageProvider source,
    RemoteEntry sidecar,
    File file,
    CancelToken cancel,
  ) async {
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
          return true;
        }
        return false;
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
        return false;
    }
  }
}
