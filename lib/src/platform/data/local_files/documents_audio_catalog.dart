import 'package:flutter/services.dart';

import '../../domain/local_audio_catalog.dart';
import '../ios_documents.dart';
import 'file_tree_audio_catalog.dart';

class DocumentsAudioCatalog extends FileTreeAudioCatalog {
  DocumentsAudioCatalog({super.runner, this.documentsPath = iosDocumentsPath});

  final Future<String> Function() documentsPath;

  @override
  Set<String> mountPoints() => const {};

  @override
  FolderChoice get folderChoice => FolderChoice.filesDialog;

  @override
  Future<String?> suggestedMusicFolder() => documentsPath();

  static const _channel = MethodChannel('hilody/documents');
  final _bookmarks = <String, Uint8List>{};

  @override
  Future<String?> pickFolder({String? initialDirectory}) =>
      _pick(initialDirectory, persist: false);

  @override
  Future<String?> pickMusicFolder({String? initialDirectory}) =>
      _pick(initialDirectory, persist: true);

  Future<String?> _pick(
    String? initialDirectory, {
    required bool persist,
  }) async {
    final folder = await _channel.invokeMapMethod<String, Object?>(
      'pickFolder',
      {'initialDirectory': initialDirectory, 'persist': persist},
    );
    if (folder == null) return null;
    final path = folder['path']! as String;
    if (persist) {
      _bookmarks.remove(path);
      if (folder['bookmark'] case final Uint8List bytes) {
        _bookmarks[path] = bytes;
      }
    }
    return path;
  }

  @override
  Uint8List? takeBookmark(String path) => _bookmarks.remove(path);

  @override
  Future<List<FolderAccess>> openAccess(
    List<({int id, Uint8List bookmark, String root})> folders,
  ) async {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'openAccess',
      [
        for (final f in folders)
          {'id': f.id, 'bookmark': f.bookmark, 'root': f.root},
      ],
    );
    return [
      for (final row in rows!)
        FolderAccess(
          id: row['id']! as int,
          ok: row['ok']! as bool,
          path: row['path'] as String?,
          bookmark: row['bookmark'] as Uint8List?,
        ),
    ];
  }

  @override
  Future<void> adoptAccess(int id, String path) =>
      _channel.invokeMethod<void>('adoptAccess', {'id': id, 'path': path});

  @override
  Future<void> discardAccess(String path) {
    _bookmarks.remove(path);
    return _channel.invokeMethod<void>('discardAccess', {'path': path});
  }

  @override
  Future<void> closeAccess(int id) =>
      _channel.invokeMethod<void>('closeAccess', {'id': id});
}
