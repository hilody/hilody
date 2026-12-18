import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../../database/tables.dart';
import '../../domain/package/image_header.dart';
import '../../domain/package/package_limits.dart';
import '../../domain/skins/skin_install_id.dart';
import '../../domain/skins/skin_manifest.dart';
import '../../domain/skins/skin_package.dart';
import '../store/plugin_files.dart' show WriteFileBytes;
import '../store/plugin_package_cache.dart' show isPlainFile;
import '../store/plugin_store_rules.dart' show isPackageDirShape;

final _log = Logger('skin_files');

Future<void> _writeFlushed(File file, List<int> bytes) async {
  final handle = await file.open(mode: FileMode.write);
  try {
    await handle.writeFrom(bytes);
    await handle.flush();
  } finally {
    await handle.close();
  }
}

/// One skin package folder found on disk.
class SkinFolder {
  const SkinFolder(this.installId, this.packageDir);

  final String installId;
  final String packageDir;

  /// `<install_id>/<package_dir>`, matching `SkinRows.livePackageFolders`.
  String get key => '$installId/$packageDir';
}

/// Package folders for installed skins:
/// `<data>/skins/<installId>/v<version>-<epochMs>/` containing `skin.json`,
/// `assets/*`, and preview images.
///
/// Folders are written whole before the database points at them and deleted
/// after the database stops pointing at them. Every path component is
/// shape-checked before touching the filesystem, and symlinks are never
/// followed.
class SkinFiles {
  SkinFiles(
    Directory dataDir, {
    int Function()? clock,
    WriteFileBytes? writeFile,
  }) : root = Directory('${dataDir.path}/skins'),
       _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
       _write = writeFile ?? _writeFlushed;

  final Directory root;
  final int Function() _clock;
  final WriteFileBytes _write;

  Directory _dir(String installId, String packageDir) =>
      Directory('${root.path}/$installId/$packageDir');

  /// Writes [package] into a new folder under [installId] and returns its
  /// `package_dir` name. On failure deletes what was written and rethrows.
  Future<String> write(String installId, SkinPackage package) async {
    if (!isSkinInstallIdShape(installId)) {
      throw ArgumentError.value(installId, 'installId', 'not a skin id');
    }
    for (final name in package.assets.keys) {
      if (!assetFileName.hasMatch(name)) {
        throw ArgumentError.value(name, 'assets', 'not an asset file name');
      }
    }
    final previews = _previewFilesToWrite(
      package.manifest.seekbarPreview,
      package.seekbarPreview,
    );
    final version = package.manifest.version;
    var stamp = _clock();
    var name = 'v$version-$stamp';
    if (!isPackageDirShape(name)) {
      throw ArgumentError.value(name, 'packageDir', 'bad folder name');
    }
    while (await _dir(installId, name).exists()) {
      name = 'v$version-${++stamp}';
    }
    final dir = _dir(installId, name);
    try {
      await dir.create(recursive: true);
      await _write(File('${dir.path}/skin.json'), package.manifestBytes);
      if (package.assets.isNotEmpty) {
        await Directory('${dir.path}/assets').create();
        for (final entry in package.assets.entries) {
          await _write(File('${dir.path}/assets/${entry.key}'), entry.value);
        }
      }
      if (previews.isNotEmpty) {
        for (final entry in previews.entries) {
          final target = File('${dir.path}/${entry.key}');
          await target.parent.create(recursive: true);
          await _write(target, entry.value);
        }
      }
    } on Object {
      await _delete(dir);
      await _pruneParent(dir);
      rethrow;
    }
    return name;
  }

  /// Reads asset [name] (`t.png`, `vinyl.json`) of [row]'s package folder.
  Future<Uint8List?> readAsset(SkinRow row, String name) {
    final packageDir = row.packageDir;
    if (packageDir == null) return Future.value();
    return readAssetAt(row.installId, packageDir, name);
  }

  /// Reads asset [name] from `<skins>/<installId>/<packageDir>/assets/<name>`.
  /// Refuses unexpected names, symlinks, and files past their cap.
  Future<Uint8List?> readAssetAt(
    String installId,
    String packageDir,
    String name,
  ) async {
    if (!isSkinInstallIdShape(installId) ||
        !isPackageDirShape(packageDir) ||
        !assetFileName.hasMatch(name)) {
      return null;
    }
    final folder = '${_dir(installId, packageDir).path}/assets';
    final file = File('$folder/$name');
    try {
      if (await FileSystemEntity.type(folder, followLinks: false) !=
              FileSystemEntityType.directory ||
          !await isPlainFile(file.path) ||
          await file.length() > assetByteCap(name)) {
        return null;
      }
      return await file.readAsBytes();
    } on FileSystemException catch (e) {
      _log.fine(
        'Skin asset not read: ${e.osError?.errorCode ?? e.runtimeType}',
      );
      return null;
    }
  }

  /// Reads the seekbar preview image of [row] for [dark] or light theme using
  /// the paths declared in [manifest]. Returns null when absent, unsafe, over
  /// [maxSkinPreviewBytes], or failing the header check.
  Future<Uint8List?> readSeekbarPreview(
    SkinRow row,
    SkinManifest manifest, {
    required bool dark,
  }) async {
    final dir = _folderOf(row);
    if (dir == null) return null;
    final relPath = dark
        ? manifest.seekbarPreview.dark
        : manifest.seekbarPreview.light;
    if (relPath == null ||
        !skinPreviewPathPattern.hasMatch(relPath) ||
        relPath.contains('..')) {
      return null;
    }
    if (relPath.startsWith('preview/')) {
      final previewDir = '${dir.path}/preview';
      if (await FileSystemEntity.type(previewDir, followLinks: false) !=
          FileSystemEntityType.directory) {
        return null;
      }
    }
    final file = File('${dir.path}/$relPath');
    try {
      if (!await isPlainFile(file.path) ||
          await file.length() > maxSkinPreviewBytes) {
        return null;
      }
      final bytes = await file.readAsBytes();
      if (readPreviewImageHeader(bytes).problem != null) return null;
      return bytes;
    } on FileSystemException {
      return null;
    }
  }

  /// Whether [row]'s package folder exists on disk with a plain `skin.json`.
  Future<bool> exists(SkinRow row) async {
    final dir = _folderOf(row);
    return dir != null &&
        await dir.exists() &&
        await isPlainFile('${dir.path}/skin.json');
  }

  Directory? _folderOf(SkinRow row) {
    final packageDir = row.packageDir;
    if (packageDir == null ||
        !isSkinInstallIdShape(row.installId) ||
        !isPackageDirShape(packageDir)) {
      return null;
    }
    return _dir(row.installId, packageDir);
  }

  /// Lists every well-named `<installId>/<packageDir>` folder under [root].
  /// Never follows symlinks.
  Future<List<SkinFolder>> listFolders() async {
    final found = <SkinFolder>[];
    if (!await root.exists()) return found;
    try {
      await for (final skin in root.list(followLinks: false)) {
        final id = _nameOf(skin);
        if (skin is! Directory || !isSkinInstallIdShape(id)) continue;
        try {
          await for (final version in skin.list(followLinks: false)) {
            final name = _nameOf(version);
            if (version is Directory && isPackageDirShape(name)) {
              found.add(SkinFolder(id, name));
            }
          }
        } on FileSystemException catch (error) {
          _log.warning('Skipped a skin folder: ${error.runtimeType}');
        }
      }
    } on FileSystemException catch (error) {
      _log.warning('Skin folder listing stopped: ${error.runtimeType}');
    }
    return found;
  }

  /// Deletes `<skins>/<installId>/<packageDir>` and prunes empty parent.
  Future<bool> deleteFolder(String installId, String packageDir) async {
    if (!isSkinInstallIdShape(installId) || !isPackageDirShape(packageDir)) {
      _log.warning('Refused to delete a skin folder with an unexpected name');
      return false;
    }
    final dir = _dir(installId, packageDir);
    final deleted = await _delete(dir);
    await _pruneParent(dir);
    return deleted;
  }

  Map<String, Uint8List> _previewFilesToWrite(
    SkinPreviewPaths paths,
    SkinPreviewImages images,
  ) {
    final out = <String, Uint8List>{};
    void add(String? relPath, Uint8List? bytes) {
      if (relPath == null || bytes == null) return;
      if (!skinPreviewPathPattern.hasMatch(relPath) || relPath.contains('..')) {
        throw ArgumentError.value(relPath, 'preview', 'bad preview path');
      }
      out[relPath] = bytes;
    }

    add(paths.light, images.light);
    add(paths.dark, images.dark);
    return out;
  }

  Future<bool> _delete(Directory dir) async {
    try {
      await dir.delete(recursive: true);
      return true;
    } on PathNotFoundException {
      return false;
    } on FileSystemException catch (error) {
      _log.warning('Could not delete a skin folder: ${error.runtimeType}');
      return false;
    }
  }

  Future<void> _pruneParent(Directory dir) async {
    final parent = dir.parent;
    try {
      if (parent.path != root.path &&
          await parent.exists() &&
          await parent.list(followLinks: false).isEmpty) {
        await parent.delete();
      }
    } on FileSystemException {
      // Harmless; the next delete or sweep retries.
    }
  }

  String _nameOf(FileSystemEntity entity) =>
      entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
}
