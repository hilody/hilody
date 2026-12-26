import 'package:collection/collection.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../library/state/cloud/cloud_account_states_impl.dart';

/// IDs belong to the adapter. Only the edges we visited define ancestry.
class FolderCloudPickerSource implements KFolderPickerSource {
  FolderCloudPickerSource(
    this.name,
    this.open, {
    this.borrow,
    this.rootLabel,
    this.onError,
    this.opensMusic = true,
  });
  final String name;
  final Future<StorageProvider> Function() open;

  /// Keeps the storage open while a level is read, when the account is edited
  /// or tried again meanwhile.
  final void Function() Function(StorageProvider)? borrow;
  final String? rootLabel;
  final void Function(SourceError)? onError;

  /// Starts in a folder named "music", when there is one. Not for a source
  /// whose folders are not directories.
  final bool opensMusic;
  final _nodes = <String, ({String label, String parent})>{};
  CancelToken? _active;
  void dispose() => _active?.cancel();

  @override
  Future<KFolderLevel> level(
    String? id, {
    required bool Function() cancelled,
  }) async {
    _active?.cancel();
    final token = _active = CancelToken();
    final provider = await open();
    final end = borrow?.call(provider);
    Future<KFolderLevel> read(String key) async {
      final entries = <KFolderEntry>[];
      String? page;
      do {
        if (cancelled() || token.isCancelled) {
          throw const SourceError(SourceErrorKind.cancelled);
        }
        final response = await provider.browseFolders(
          key.isEmpty ? null : key,
          pageToken: page,
          cancel: token,
        );
        if (cancelled() || token.isCancelled) {
          throw const SourceError(SourceErrorKind.cancelled);
        }
        switch (response) {
          case Err(:final error):
            if (error.kind == SourceErrorKind.notFound && key.isNotEmpty) {
              return read(_nodes.remove(key)?.parent ?? '');
            }
            onError?.call(error);
            throw error;
          case Ok(:final value):
            page = value.nextPageToken;
            for (final folder in value.folders) {
              if (folder.id.isEmpty || folder.id == key) continue;
              _nodes[folder.id] = (label: folder.name, parent: key);
              entries.add(KFolderEntry(id: folder.id, name: folder.name));
            }
        }
      } while (page != null);
      entries.sort((a, b) => compareNatural(a.name, b.name));
      final trail = <KFolderCrumb>[];
      var cursor = key;
      final seen = <String>{};
      while (cursor.isNotEmpty && seen.add(cursor)) {
        cursor = _nodes[cursor]?.parent ?? '';
        trail.insert(
          0,
          KFolderCrumb(id: cursor, label: _nodes[cursor]?.label ?? name),
        );
      }
      final title = _nodes[key]?.label ?? name;
      final path = trail.map((e) => e.label);
      return KFolderLevel(
        id: key,
        title: title,
        kind: key.isEmpty ? KFolderKind.cloud : KFolderKind.folder,
        parentId: _nodes[key]?.parent,
        trail: trail,
        parentPath: trail.isEmpty ? rootLabel : path.join(' › '),
        fullPath: [...path, title].join(' › '),
        entries: entries,
      );
    }

    try {
      final result = await read(_nodes.containsKey(id) ? id! : '');
      if (id == null && opensMusic) {
        final music = result.entries.firstWhereOrNull(
          (e) => const {'music', 'nhạc'}.contains(e.name.toLowerCase()),
        );
        if (music != null) return await read(music.id);
      }
      return result;
    } finally {
      end?.call();
    }
  }
}
