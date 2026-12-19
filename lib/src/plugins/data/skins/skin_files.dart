import 'dart:async';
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
import '../store/plugin_store_rules.dart' show isPackageDirShape;
import 'skin_storage_lock.dart';

final _log = Logger('skin_files');

/// Default time bound for reading one file from a skin package directory.
const Duration defaultSkinFileReadTimeout = Duration(seconds: 2);

Future<Uint8List?> _readBoundedFile(
  File file,
  int maxBytes, {
  required Duration timeout,
}) async {
  final handle = await file.open(mode: FileMode.read).timeout(timeout);
  try {
    final bytes = await handle.read(maxBytes + 1).timeout(timeout);
    if (bytes.length > maxBytes) return null;
    return bytes;
  } finally {
    unawaited(handle.close().catchError((Object _) {}));
  }
}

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
    SkinStorageLock? lock,
  }) : _dataDir = dataDir,
       root = Directory('${dataDir.path}/skins'),
       _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
       _write = writeFile ?? _writeFlushed,
       _lock = lock ?? SkinStorageLock(dataDir);

  final Directory _dataDir;
  final Directory root;
  final int Function() _clock;
  final WriteFileBytes _write;
  final SkinStorageLock _lock;

  /// Cross-process lock file under `<data>/skins/`.
  File get lockFile => _lock.lockFile;

  /// Runs [action] while holding the cross-process skin storage lock.
  Future<T> withLock<T>(Future<T> Function() action) => _lock.withLock(action);

  Directory _installDir(String installId) =>
      Directory('${root.path}/$installId');

  Directory _dir(String installId, String packageDir) =>
      Directory('${root.path}/$installId/$packageDir');

  bool _isRealDirSync(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) ==
      FileSystemEntityType.directory;

  bool _isRealFileSync(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) ==
      FileSystemEntityType.file;

  /// Verifies that every directory level under the trusted data root
  /// (`skins/`, `<installId>/`, `<packageDir>/`) is a real directory.
  bool _hasRealVersionAncestorsSync(String installId, String packageDir) =>
      _isRealDirSync(root.path) &&
      _isRealDirSync(_installDir(installId).path) &&
      _isRealDirSync(_dir(installId, packageDir).path);

  void _ensureRealDirSync(String path) {
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type == FileSystemEntityType.directory) return;
    if (type == FileSystemEntityType.notFound) {
      Directory(path).createSync(recursive: false);
      if (!_isRealDirSync(path)) {
        throw FileSystemException('Path is not a real directory', path);
      }
      return;
    }
    throw FileSystemException('Refused non-directory path', path);
  }

  void _ensureSafeRootSync() {
    final dataType = FileSystemEntity.typeSync(
      _dataDir.path,
      followLinks: false,
    );
    if (dataType == FileSystemEntityType.notFound) {
      _dataDir.createSync(recursive: true);
    } else if (dataType != FileSystemEntityType.directory) {
      throw FileSystemException('Data root is not a directory', _dataDir.path);
    }
    _ensureRealDirSync(root.path);
  }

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
    _ensureSafeRootSync();
    final installDir = _installDir(installId);
    _ensureRealDirSync(installDir.path);

    while (FileSystemEntity.typeSync(
          _dir(installId, name).path,
          followLinks: false,
        ) !=
        FileSystemEntityType.notFound) {
      name = 'v$version-${++stamp}';
    }
    final dir = _dir(installId, name);
    try {
      _ensureRealDirSync(dir.path);
      await _write(File('${dir.path}/skin.json'), package.manifestBytes);
      if (package.assets.isNotEmpty) {
        _ensureRealDirSync('${dir.path}/assets');
        for (final entry in package.assets.entries) {
          await _write(File('${dir.path}/assets/${entry.key}'), entry.value);
        }
      }
      if (previews.isNotEmpty) {
        for (final entry in previews.entries) {
          if (entry.key.startsWith('preview/')) {
            _ensureRealDirSync('${dir.path}/preview');
          }
          final target = File('${dir.path}/${entry.key}');
          await _write(target, entry.value);
        }
      }
    } on Object {
      if (_hasRealVersionAncestorsSync(installId, name)) {
        await _delete(dir);
      }
      await _pruneInstallParent(installId);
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
  /// Refuses unexpected names, symlinks at any level, and files past their cap.
  /// Bounds the read by [timeout] (rethrows [TimeoutException] on expiry).
  Future<Uint8List?> readAssetAt(
    String installId,
    String packageDir,
    String name, {
    Duration timeout = defaultSkinFileReadTimeout,
  }) async {
    if (!isSkinInstallIdShape(installId) ||
        !isPackageDirShape(packageDir) ||
        !assetFileName.hasMatch(name)) {
      return null;
    }
    if (!_hasRealVersionAncestorsSync(installId, packageDir)) return null;
    final folder = '${_dir(installId, packageDir).path}/assets';
    final file = File('$folder/$name');
    final cap = assetByteCap(name);
    try {
      if (!_isRealDirSync(folder) ||
          !_isRealFileSync(file.path) ||
          await file.length().timeout(timeout) > cap) {
        return null;
      }
      return await _readBoundedFile(file, cap, timeout: timeout);
    } on FileSystemException catch (e) {
      _log.fine(
        'Skin asset not read: ${e.osError?.errorCode ?? e.runtimeType}',
      );
      return null;
    }
  }

  /// Reads preview image [relPath] from `<skins>/<installId>/<packageDir>/<relPath>`.
  /// Refuses unexpected or escaping paths, symlinks at any level, and files
  /// over [maxSkinPreviewBytes]. Bounds the read by [timeout].
  Future<Uint8List?> readPreviewAt(
    String installId,
    String packageDir,
    String relPath, {
    Duration timeout = defaultSkinFileReadTimeout,
  }) async {
    if (!isSkinInstallIdShape(installId) ||
        !isPackageDirShape(packageDir) ||
        !skinPreviewPathPattern.hasMatch(relPath) ||
        relPath.contains('..')) {
      return null;
    }
    if (!_hasRealVersionAncestorsSync(installId, packageDir)) return null;
    final dir = _dir(installId, packageDir);
    if (relPath.startsWith('preview/')) {
      if (!_isRealDirSync('${dir.path}/preview')) return null;
    }
    final file = File('${dir.path}/$relPath');
    try {
      if (!_isRealFileSync(file.path) ||
          await file.length().timeout(timeout) > maxSkinPreviewBytes) {
        return null;
      }
      return await _readBoundedFile(
        file,
        maxSkinPreviewBytes,
        timeout: timeout,
      );
    } on FileSystemException catch (e) {
      _log.fine(
        'Skin preview not read: ${e.osError?.errorCode ?? e.runtimeType}',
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
    Duration timeout = defaultSkinFileReadTimeout,
  }) async {
    final packageDir = row.packageDir;
    if (packageDir == null) return null;
    final relPath = dark
        ? manifest.seekbarPreview.dark
        : manifest.seekbarPreview.light;
    if (relPath == null) return null;
    final Uint8List? bytes;
    try {
      bytes = await readPreviewAt(
        row.installId,
        packageDir,
        relPath,
        timeout: timeout,
      );
    } on TimeoutException {
      return null;
    }
    if (bytes == null || readPreviewImageHeader(bytes).problem != null) {
      return null;
    }
    return bytes;
  }

  /// Whether [row]'s package folder exists as real directories on disk with a
  /// plain `skin.json`.
  Future<bool> exists(SkinRow row) async {
    final dir = _folderOf(row);
    if (dir == null) return false;
    final packageDir = row.packageDir!;
    return _hasRealVersionAncestorsSync(row.installId, packageDir) &&
        _isRealFileSync('${dir.path}/skin.json');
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

  /// Lists every well-named `<installId>/<packageDir>` real directory under
  /// [root]. Never follows symlinks at any level.
  Future<List<SkinFolder>> listFolders() async {
    final found = <SkinFolder>[];
    if (!_isRealDirSync(root.path)) return found;
    try {
      await for (final skin in root.list(followLinks: false)) {
        final id = _nameOf(skin);
        if (skin is! Directory ||
            !_isRealDirSync(skin.path) ||
            !isSkinInstallIdShape(id)) {
          continue;
        }
        try {
          await for (final version in skin.list(followLinks: false)) {
            final name = _nameOf(version);
            if (version is Directory &&
                _isRealDirSync(version.path) &&
                isPackageDirShape(name)) {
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

  /// Deletes `<skins>/<installId>/<packageDir>` when every directory level is
  /// real (never following links), then prunes an empty install parent.
  Future<bool> deleteFolder(String installId, String packageDir) async {
    if (!isSkinInstallIdShape(installId) || !isPackageDirShape(packageDir)) {
      _log.warning('Refused to delete a skin folder with an unexpected name');
      return false;
    }
    if (!_hasRealVersionAncestorsSync(installId, packageDir)) {
      return false;
    }
    final dir = _dir(installId, packageDir);
    final deleted = await _delete(dir);
    await _pruneInstallParent(installId);
    return deleted;
  }

  /// Deletes verified-empty real `<installId>` directories under [root].
  /// Must be called under [withLock]. Never follows symlinks.
  Future<int> pruneEmptyInstallParents() async {
    if (!_isRealDirSync(root.path)) return 0;
    var pruned = 0;
    try {
      await for (final entity in root.list(followLinks: false)) {
        final id = _nameOf(entity);
        if (entity is! Directory ||
            !_isRealDirSync(entity.path) ||
            !isSkinInstallIdShape(id)) {
          continue;
        }
        try {
          if (await entity.list(followLinks: false).isEmpty &&
              _isRealDirSync(entity.path)) {
            await entity.delete();
            pruned++;
          }
        } on FileSystemException {
          // Harmless; the next sweep retries.
        }
      }
    } on FileSystemException catch (error) {
      _log.warning('Pruning empty skin parents stopped: ${error.runtimeType}');
    }
    return pruned;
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

  Future<void> _pruneInstallParent(String installId) async {
    if (!_isRealDirSync(root.path)) return;
    final parent = _installDir(installId);
    try {
      if (_isRealDirSync(parent.path) &&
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
