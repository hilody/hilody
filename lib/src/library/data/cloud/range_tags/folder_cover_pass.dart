import 'dart:io';
import 'dart:typed_data';

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../domain/cloud/range_tags/tag_budget.dart';
import '../cloud_sidecars.dart';

/// The source's picture of a file. Throws [SourceError].
typedef FetchCover = Future<Uint8List?> Function(String locator);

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

/// Writes the unfetched ranges of [picture] into its mirror [file].
Future<void> fillPictureGaps(
  File file,
  EmbeddedPicture picture,
  Future<Uint8List> Function(TagRange) read,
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
}

/// Keep one pass per account scan so folders spanning batches share a key.
final class FolderCoverPass {
  FolderCoverPass(this.index, this.extract, {this.limit = 32 * 1024 * 1024});
  final CloudSidecars index;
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

  /// Whether [visit] is sure to fetch the gaps of [picture].
  bool fetches(String locator, EmbeddedPicture picture) {
    if (picture.totalLength <= 0 || picture.totalLength > limit) return false;
    final folder = folderKeyOf(locator);
    if (!keys.containsKey(folder)) return true;
    return picture.signature != _folderSignatures[folder] &&
        !(_bySignature[folder]?.containsKey(picture.signature) ?? false);
  }

  Future<void> visit(
    FetchCover source,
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
    await fillPictureGaps(file, picture, read);
    if (cancel.isCancelled) throw const SourceError(SourceErrorKind.cancelled);
    return extract(file.path, sidecars: false);
  }

  Future<String?> _extractSidecar(
    FetchCover source,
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
    FetchCover fetch,
    RemoteEntry sidecar,
    File file,
    CancelToken cancel,
  ) async {
    if (_failedSidecars.contains(sidecar.locator)) {
      throw const FolderCoverSkipped();
    }
    final Uint8List? value;
    try {
      value = await fetch(sidecar.locator);
    } on SourceError catch (e) {
      if (e.kind == SourceErrorKind.notFound) return false;
      final status = e.statusCode;
      // Not asked again for the other songs of its folder in this pass.
      if (e.kind == SourceErrorKind.protocol ||
          e.kind == SourceErrorKind.timeout ||
          (e.kind == SourceErrorKind.unreachable && status == null) ||
          status == 403 ||
          (status != null && status >= 500 && status < 600)) {
        _failedSidecars.add(sidecar.locator);
      }
      rethrow;
    }
    if (value == null || value.length > limit) return false;
    final ext = fileExtensionOf(sidecar.locator);
    if (!const {'jpg', 'jpeg', 'png'}.contains(ext)) {
      throw const FormatException();
    }
    await File('${file.parent.path}/cover.$ext').writeAsBytes(value);
    return true;
  }
}
