import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../foundation/ids/plugin_install_id.dart';

final _log = Logger('database.migration');

/// One seekbar plugin row removed during schema migration v4.
typedef RemovedSeekbarPlugin = ({String installId, String? packageDir});

/// Best-effort wrapper around [resolveDbPath] and
/// [deleteRemovedSeekbarPluginDirs] so a failure looking up the database path
/// after commit never fails `onUpgrade`.
Future<void> cleanUpRemovedSeekbarPluginDirs(
  Future<String> Function() resolveDbPath,
  List<RemovedSeekbarPlugin> removed,
) async {
  if (removed.isEmpty) return;
  final String dbPath;
  try {
    dbPath = await resolveDbPath();
  } on Object catch (error) {
    _log.warning(
      'Could not resolve database path for seekbar plugin cleanup: '
      '${error.runtimeType}',
    );
    return;
  }
  await deleteRemovedSeekbarPluginDirs(dbPath, removed);
}

/// Best-effort deletion of package directories for seekbar plugins removed by
/// schema migration v4. Must run only after the database transaction commits.
///
/// Validates every [installId] with [isInstallIdShape] and every version folder
/// with [isPackageDirShape], refuses symbolic links (`followLinks: false`),
/// never touches directories of other install IDs, and logs failures without
/// throwing.
Future<void> deleteRemovedSeekbarPluginDirs(
  String dbPath,
  List<RemovedSeekbarPlugin> removed,
) async {
  if (removed.isEmpty || dbPath.isEmpty) return;
  final pluginsRoot = Directory(p.join(File(dbPath).parent.path, 'plugins'));
  final FileSystemEntityType rootType;
  try {
    rootType = await FileSystemEntity.type(
      pluginsRoot.path,
      followLinks: false,
    );
  } on FileSystemException catch (error) {
    _log.warning('Could not inspect plugins directory: ${error.runtimeType}');
    return;
  }
  if (rootType == FileSystemEntityType.notFound) return;
  if (rootType != FileSystemEntityType.directory) {
    _log.warning('Skipped seekbar plugin cleanup: plugins root is not a dir');
    return;
  }

  for (final entry in removed) {
    if (!isInstallIdShape(entry.installId)) {
      _log.warning('Skipped seekbar plugin cleanup: invalid install id');
      continue;
    }
    final pluginDir = Directory(p.join(pluginsRoot.path, entry.installId));
    final FileSystemEntityType dirType;
    try {
      dirType = await FileSystemEntity.type(pluginDir.path, followLinks: false);
    } on FileSystemException catch (error) {
      _log.warning(
        'Could not inspect seekbar plugin folder: ${error.runtimeType}',
      );
      continue;
    }
    if (dirType == FileSystemEntityType.notFound) continue;
    if (dirType != FileSystemEntityType.directory) {
      _log.warning(
        'Skipped seekbar plugin cleanup: plugin folder is not a real dir',
      );
      continue;
    }

    final targetDirs = <String>{};
    final recorded = entry.packageDir;
    if (recorded != null) {
      if (isPackageDirShape(recorded)) {
        targetDirs.add(recorded);
      } else {
        _log.warning('Skipped seekbar plugin cleanup: invalid package dir');
      }
    }
    try {
      await for (final child in pluginDir.list(followLinks: false)) {
        final name = p.basename(child.path);
        if (child is Directory && isPackageDirShape(name)) {
          targetDirs.add(name);
        }
      }
    } on FileSystemException catch (error) {
      _log.warning(
        'Could not list seekbar plugin folder: ${error.runtimeType}',
      );
    }

    for (final name in targetDirs) {
      final versionPath = p.join(pluginDir.path, name);
      try {
        final type = await FileSystemEntity.type(
          versionPath,
          followLinks: false,
        );
        if (type == FileSystemEntityType.directory) {
          await Directory(versionPath).delete(recursive: true);
        } else if (type != FileSystemEntityType.notFound) {
          _log.warning(
            'Skipped seekbar plugin cleanup: package entry is not a real dir',
          );
        }
      } on PathNotFoundException {
        // Already removed.
      } on FileSystemException catch (error) {
        _log.warning(
          'Could not delete seekbar plugin package folder: '
          '${error.runtimeType}',
        );
      }
    }

    try {
      if (await FileSystemEntity.type(pluginDir.path, followLinks: false) ==
              FileSystemEntityType.directory &&
          await pluginDir.list(followLinks: false).isEmpty) {
        await pluginDir.delete();
      }
    } on PathNotFoundException {
      // Already removed.
    } on FileSystemException catch (error) {
      _log.warning(
        'Could not prune empty seekbar plugin folder: ${error.runtimeType}',
      );
    }
  }
}
