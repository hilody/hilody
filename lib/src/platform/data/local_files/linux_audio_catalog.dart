import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:logging/logging.dart';

import '../../domain/local_audio_catalog.dart';
import 'file_tree_audio_catalog.dart';
import 'mount_points.dart';
import 'xdg_music_folder.dart';

/// [LocalAudioCatalog] for Linux: any folder, picked in the system dialog.
class LinuxAudioCatalog extends FileTreeAudioCatalog {
  LinuxAudioCatalog({
    super.runner,
    Map<String, String>? environment,
    Set<String> Function()? mountPoints,
  }) : _env = environment ?? Platform.environment,
       _mountPoints = mountPoints ?? readMountPoints;

  static final _log = Logger('platform.files');

  final Map<String, String> _env;
  final Set<String> Function() _mountPoints;

  @override
  Set<String> mountPoints() => _mountPoints();

  @override
  FolderChoice get folderChoice => FolderChoice.systemDialog;

  @override
  Future<String?> suggestedMusicFolder() => readXdgMusicDirectory(_env);

  @override
  Future<String?> pickFolder({String? initialDirectory}) async {
    try {
      return await getDirectoryPath(initialDirectory: initialDirectory);
    } on Exception catch (error, stack) {
      _log.warning('Folder dialog failed', error, stack);
      return null;
    }
  }
}
