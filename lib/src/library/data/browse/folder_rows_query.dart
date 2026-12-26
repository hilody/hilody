import 'package:drift/drift.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../database/database.dart';
import '../../domain/browse/folder_tree.dart';

const _chunk = 500;

/// The live library folders of the accounts whose source scans.
Future<List<CloudFolderRoot>> cloudFolderRoots(
  AppDatabase db, {
  required CloudSourceTraits? Function(String kind) traitsOf,
}) async {
  final rows = await db
      .customSelect(
        """
 SELECT s.id,s.uid,s.kind,s.name,s.root,f.folder_key,f.display_path
 FROM remote_library_folders f JOIN sources s ON s.id=f.source_id
 WHERE s.deleted_at IS NULL AND f.deleted_at IS NULL
 """,
        readsFrom: {db.sources, db.remoteLibraryFolders},
      )
      .map(
        (r) => CloudFolderRoot(
          sourceId: r.read<int>('id'),
          sourceUid: r.read<String>('uid'),
          kind: r.read<String>('kind'),
          accountName: r.read<String>('name'),
          host: _hostOf(r.readNullable<String>('root')),
          folderKey: r.read<String>('folder_key'),
          displayPath: r.read<String>('display_path'),
          songsDirectly:
              traitsOf(r.read<String>('kind'))?.songsDirectlyInFolder ?? false,
        ),
      )
      .get();
  final roots = [
    for (final root in rows)
      if (traitsOf(root.kind)?.scansIntoLibrary ?? false) root,
  ];
  roots.sort((a, b) {
    final account = a.accountName.compareTo(b.accountName);
    if (account != 0) {
      return account;
    }
    final name = a.folderName.compareTo(b.folderName);
    if (name != 0) {
      return name;
    }
    final source = a.sourceId.compareTo(b.sourceId);
    return source != 0 ? source : a.folderKey.compareTo(b.folderKey);
  });
  return roots;
}

/// Host (and explicit non-default port) of a source base URL, never user info
/// or path; empty on null or parse failure.
String _hostOf(String? root) {
  if (root == null || root.isEmpty) return '';
  final uri = Uri.tryParse(root);
  if (uri == null || uri.host.isEmpty) return '';
  final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
  return uri.hasPort ? '$host:${uri.port}' : host;
}

/// The visible files of [sourceIds] as tree input. Excluded folders are
/// absent because their tracks are hidden. Path-based files only: the `status`
/// term keeps `tracks_status (status, source_id)` as the access path.
Future<List<FolderRow>> folderRows(AppDatabase db, List<int> sourceIds) async {
  final out = <FolderRow>[];
  for (var i = 0; i < sourceIds.length; i += _chunk) {
    final ids = sourceIds.sublist(
      i,
      i + _chunk > sourceIds.length ? sourceIds.length : i + _chunk,
    );
    final rows = await db
        .customSelect(
          'SELECT t.source_id, t.rel_path, t.cover_key FROM tracks t '
          'WHERE ${localFileWhere('t')} '
          "AND t.rel_path <> '' "
          'AND t.source_id IN (${List.filled(ids.length, '?').join(',')})',
          variables: [for (final id in ids) Variable.withInt(id)],
          readsFrom: {db.tracks},
        )
        .get();
    for (final r in rows) {
      out.add((
        sourceId: r.read<int>('source_id'),
        locator: r.read<String>('rel_path'),
        coverKey: r.readNullable<String>('cover_key'),
      ));
    }
  }
  return out;
}
