import 'package:drift/drift.dart';

import 'folder_range.dart';
import 'row_uids.dart';
import 'tables.dart';
import 'track_visibility.dart';

typedef FolderReceipt = ({
  int folderId,
  int updatedAt,
  List<String> absorbedChildKeys,
  bool revivedTombstone,
});

sealed class AddFolderResult {
  const AddFolderResult();
}

final class FolderAdded extends AddFolderResult {
  const FolderAdded(this.receipt);
  final FolderReceipt receipt;
}

final class AlreadyCovered extends AddFolderResult {
  const AlreadyCovered(this.byKey);
  final String byKey;
}

typedef FolderCondition = ({String sql, List<Object> args});

/// Membership predicate on tracks. ID-based providers will replace the
/// path range here while retaining the same interface.
FolderCondition libraryFolderTracks(int sourceId, String folderKey) {
  final range = folderLocatorRange(folderKey);
  if (range == null) {
    return (sql: 'source_id = ?', args: [sourceId]);
  }
  return (
    sql: 'source_id = ? AND locator >= ? AND locator < ?',
    args: [sourceId, range.from, range.to],
  );
}

bool _covers(String parent, String key) =>
    parent.isEmpty || key == parent || key.startsWith('$parent/');

Future<List<RemoteLibraryFolder>> liveRemoteLibraryFolders(
  DatabaseConnectionUser db,
  int sourceId,
) {
  return db
      .customSelect(
        'SELECT * FROM remote_library_folders WHERE source_id=? AND deleted_at IS NULL ORDER BY folder_key',
        variables: [Variable(sourceId)],
      )
      .map(
        (row) => RemoteLibraryFolder(
          id: row.read<int>('id'),
          uid: row.read<String>('uid'),
          sourceId: sourceId,
          folderKey: row.read<String>('folder_key'),
          displayPath: row.read<String>('display_path'),
          addedAt: row.read<int>('added_at'),
          updatedAt: row.read<int>('updated_at'),
          deletedAt: null,
        ),
      )
      .get();
}

/// Names the live folder [key] again. Only `display_path` changes: no track or
/// scan node. A source without `songsDirectlyInFolder` builds its tree from
/// that column, so only such a source may call this. A blank [name] is
/// ignored.
Future<void> renameRemoteLibraryFolder(
  DatabaseConnectionUser db,
  int sourceId,
  String key,
  String name,
  int now,
) async {
  if (name.trim().isEmpty) return;
  final changed = await db.customUpdate(
    'UPDATE remote_library_folders SET display_path=?,updated_at=max(updated_at+1,?) WHERE source_id=? AND folder_key=? AND deleted_at IS NULL AND display_path<>?',
    variables: [
      Variable(name),
      Variable(now),
      Variable(sourceId),
      Variable(key),
      Variable(name),
    ],
    updateKind: UpdateKind.update,
  );
  if (changed > 0) {
    db.notifyUpdates({const TableUpdate('remote_library_folders')});
  }
}

/// The name of folder [key], also of a removed one: a source with
/// `songsDirectlyInFolder` has no other text for it.
Future<String?> libraryFolderName(
  DatabaseConnectionUser db,
  int sourceId,
  String key,
) => db
    .customSelect(
      'SELECT display_path FROM remote_library_folders WHERE source_id=? AND folder_key=?',
      variables: [Variable(sourceId), Variable(key)],
    )
    .map((row) => row.read<String>('display_path'))
    .getSingleOrNull();

Future<void> clearRemoteScanNodes(
  DatabaseConnectionUser db,
  int id,
  String key,
) async {
  final range = folderLocatorRange(key);
  await db.customStatement(
    'DELETE FROM remote_scan_nodes WHERE source_id=? ${range == null ? '' : 'AND (node_key=? OR (node_key>=? AND node_key<?))'}',
    [
      id,
      if (range != null) ...[key, range.from, range.to],
    ],
  );
  db.notifyUpdates({const TableUpdate('remote_scan_nodes')});
}

Future<void> _tombstone(
  DatabaseConnectionUser db,
  int id,
  String key,
  int now,
) async {
  await db.customStatement(
    'UPDATE remote_library_folders SET deleted_at=?,updated_at=max(updated_at+1,?) WHERE source_id=? AND folder_key=? AND deleted_at IS NULL',
    [now, now, id, key],
  );
  db.notifyUpdates({const TableUpdate('remote_library_folders')});
}

Future<({int id, bool revived, int updatedAt})> _activate(
  DatabaseConnectionUser db,
  int sourceId,
  String key,
  String path,
  int now,
) async {
  final source = await db
      .customSelect(
        'SELECT uid FROM sources WHERE id=?',
        variables: [Variable(sourceId)],
      )
      .getSingle();
  final uid = libraryFolderUid(source.read<String>('uid'), key);
  final existing = await db
      .customSelect(
        'SELECT id,updated_at FROM remote_library_folders WHERE source_id=? AND folder_key=?',
        variables: [Variable(sourceId), Variable(key)],
      )
      .getSingleOrNull();
  final int id;
  if (existing != null) {
    id = existing.read<int>('id');
    // Keep add receipts distinct even if the clock stalls or goes backwards.
    final last = existing.read<int>('updated_at');
    if (now <= last) now = last + 1;
    await db.customStatement(
      'UPDATE remote_library_folders SET deleted_at=NULL,display_path=?,updated_at=? WHERE id=?',
      [path, now, id],
    );
  } else {
    id = await db.customInsert(
      'INSERT INTO remote_library_folders(uid,source_id,folder_key,display_path,added_at,updated_at) VALUES(?,?,?,?,?,?)',
      variables: [
        Variable(uid),
        Variable(sourceId),
        Variable(key),
        Variable(path),
        Variable(now),
        Variable(now),
      ],
    );
  }
  db.notifyUpdates({const TableUpdate('remote_library_folders')});
  return (id: id, revived: existing != null, updatedAt: now);
}

Future<AddFolderResult> addRemoteLibraryFolder(
  DatabaseConnectionUser db,
  int sourceId,
  String folderKey,
  String displayPath,
  int now,
) => db.transaction(() async {
  final live = await liveRemoteLibraryFolders(db, sourceId);
  final children = <String>[];
  for (final f in live) {
    if (_covers(f.folderKey, folderKey)) {
      // A display path equal to the key is a caller without a name.
      if (f.folderKey == folderKey && displayPath != folderKey) {
        await renameRemoteLibraryFolder(
          db,
          sourceId,
          folderKey,
          displayPath,
          now,
        );
      }
      return AlreadyCovered(f.folderKey);
    }
    if (_covers(folderKey, f.folderKey)) {
      children.add(f.folderKey);
    }
  }
  for (final key in children) {
    await _tombstone(db, sourceId, key, now);
  }
  final added = await _activate(db, sourceId, folderKey, displayPath, now);
  final scope = libraryFolderTracks(sourceId, folderKey);
  await db.customStatement(
    "UPDATE tracks SET status='missing',lib=0,missing_since=?,updated_at=? WHERE ${scope.sql} AND +status='hidden'",
    [now, now, ...scope.args],
  );
  db.notifyUpdates({const TableUpdate('tracks')});
  await clearRemoteScanNodes(db, sourceId, folderKey);
  // A checkpoint from before a removal: its songs were hidden since, so the
  // folder counts as unfinished until a scan lists it again.
  await db.customStatement(
    'UPDATE source_mounts SET scan_cursor=json_set(scan_cursor,'
    r"'$.partial',json_insert("
    r"COALESCE(json_extract(scan_cursor,'$.partial'),'[]'),'$[#]',?)) "
    'WHERE source_id=? AND json_valid(scan_cursor)',
    [folderKey, sourceId],
  );
  return FolderAdded((
    folderId: added.id,
    updatedAt: added.updatedAt,
    absorbedChildKeys: List.unmodifiable(children),
    revivedTombstone: added.revived,
  ));
});

/// Visible Library track count and how many leave on cloud account deletion.
typedef CloudAccountDeleteCounts = ({int total, int leaving});

/// SQL `EXISTS` predicate true when [trackColumn] is held by Favorites or a
/// live user playlist (normal or imported). Saved queues, mood playlists,
/// tombstoned playlists/entries, and saved remote albums/playlists do not
/// retain a song when its cloud account is deleted.
String cloudAccountRetainedTrackSql(String trackColumn) =>
    'EXISTS ('
    'SELECT 1 FROM playlist_entries hold_e '
    'JOIN playlists hold_p ON hold_p.id = hold_e.playlist_id '
    'WHERE hold_e.track_id = $trackColumn '
    'AND hold_e.deleted_at IS NULL '
    'AND hold_p.deleted_at IS NULL '
    "AND (hold_p.kind IS NULL OR hold_p.kind = '${PlaylistKind.favorites}')"
    ')';

/// Returns the visible Library track count and how many leave when cloud
/// account [uid] is deleted by [retireCloudAccount], read from one snapshot
/// using [cloudAccountRetainedTrackSql].
Future<CloudAccountDeleteCounts> cloudAccountDeleteCounts(
  DatabaseConnectionUser db,
  String uid,
) async {
  final row = await db
      .customSelect(
        'SELECT COUNT(*) AS total, '
        'COALESCE(SUM(CASE WHEN NOT ${cloudAccountRetainedTrackSql('t.id')} '
        'THEN 1 ELSE 0 END), 0) AS leaving '
        'FROM tracks t '
        'JOIN sources s ON s.id = t.source_id '
        "WHERE s.uid = ? AND ${visibleTrackWhere('t')}",
        variables: [Variable(uid)],
      )
      .getSingle();
  return (total: row.read<int>('total'), leaving: row.read<int>('leaving'));
}

/// Retires a deleted cloud account's saved items and Library tracks.
///
/// Drops every saved album and playlist of [sourceId] (cascading its track
/// holds). Every song leaves the Library unless held by
/// [cloudAccountRetainedTrackSql]: held `present`/`missing` rows become
/// `remote` references (`in_library = 1`); unheld `present`/`missing` rows
/// become `hidden` (`in_library = 0`); unheld `remote` rows clear
/// `in_library` so they leave the Library while keeping history rows intact.
Future<void> retireCloudAccount(
  DatabaseConnectionUser db,
  int sourceId,
  int now,
) async {
  final retained = cloudAccountRetainedTrackSql('tracks.id');
  await db.customStatement('DELETE FROM saved_items WHERE source_id = ?', [
    sourceId,
  ]);
  await db.customStatement(
    """
    UPDATE tracks SET (status, in_library, lib) = (
      SELECT CASE WHEN retained THEN 'remote' ELSE 'hidden' END,
             retained, retained AND dup_hidden = 0
      FROM (SELECT $retained AS retained)
    ), missing_since = NULL, updated_at = ?
    WHERE source_id = ? AND +status IN ('present', 'missing')
    """,
    [now, sourceId],
  );
  await db.customStatement(
    """
    UPDATE tracks SET in_library = 0, lib = 0, updated_at = ?
    WHERE source_id = ? AND +status = 'remote' AND in_library = 1
      AND NOT $retained
    """,
    [now, sourceId],
  );
  db.notifyUpdates({
    const TableUpdate('tracks'),
    const TableUpdate('saved_items'),
    const TableUpdate('saved_item_tracks'),
  });
}

/// Keep saved files as remote references. Never change an existing reference.
Future<void> retireCloudTracks(
  DatabaseConnectionUser db,
  int sourceId,
  String key,
  int now, {
  Iterable<String> except = const [],
}) async {
  final scope = libraryFolderTracks(sourceId, key);
  final keep = [
    for (final child in except)
      // Rebasing can leave references above the current account root.
      if (child.isEmpty)
        (sql: "locator NOT GLOB '../*'", args: const <Object>[])
      else
        libraryFolderTracks(sourceId, child),
  ];
  final exclusions = keep.map((c) => ' AND NOT (${c.sql})').join();
  final retained = cloudAccountRetainedTrackSql('tracks.id');
  await db.customStatement(
    // added_at is required and retains the original scan or save date.
    """
    UPDATE tracks SET (status, in_library, lib) = (
      SELECT CASE WHEN saved THEN 'remote' ELSE 'hidden' END,
             saved, saved AND dup_hidden=0
      FROM (
        SELECT in_library=1 OR $retained AS saved
      )
    ), missing_since=NULL, updated_at=?
    WHERE ${scope.sql}$exclusions AND +status IN ('present','missing')
    """,
    [now, ...scope.args, for (final c in keep) ...c.args],
  );
  db.notifyUpdates({const TableUpdate('tracks')});
}

Future<void> removeRemoteLibraryFolder(
  DatabaseConnectionUser db,
  int sourceId,
  String folderKey,
  int now,
) => db.transaction(() async {
  final live = await liveRemoteLibraryFolders(db, sourceId);
  if (!live.any((f) => f.folderKey == folderKey)) {
    return;
  }
  await _tombstone(db, sourceId, folderKey, now);
  await retireCloudTracks(db, sourceId, folderKey, now);
  await clearRemoteScanNodes(db, sourceId, folderKey);
});

/// Returns false for a stale receipt. Undo restores absorbed folders but
/// their device scan nodes were cleared on add. The next scan relists them.
Future<bool> revertAdd(
  DatabaseConnectionUser db,
  int sourceId,
  FolderReceipt receipt,
  int now,
) => db.transaction(() async {
  final row = await db
      .customSelect(
        'SELECT folder_key FROM remote_library_folders WHERE id=? AND source_id=? AND updated_at=? AND deleted_at IS NULL',
        variables: [
          Variable(receipt.folderId),
          Variable(sourceId),
          Variable(receipt.updatedAt),
        ],
      )
      .getSingleOrNull();
  if (row == null) return false;
  final key = row.read<String>('folder_key');
  await _tombstone(db, sourceId, key, now);
  for (final child in receipt.absorbedChildKeys) {
    await db.customStatement(
      'UPDATE remote_library_folders SET deleted_at=NULL,updated_at=max(updated_at+1,?) WHERE source_id=? AND folder_key=?',
      [now, sourceId, child],
    );
  }
  await retireCloudTracks(
    db,
    sourceId,
    key,
    now,
    except: receipt.absorbedChildKeys,
  );
  await clearRemoteScanNodes(db, sourceId, key);
  return true;
});

Future<void> rehideOutsideLibraryFolders(
  DatabaseConnectionUser db,
  int sourceId,
  int now,
) => db.transaction(() async {
  final live = await liveRemoteLibraryFolders(db, sourceId);
  await retireCloudTracks(
    db,
    sourceId,
    '',
    now,
    except: live.map((f) => f.folderKey),
  );
});

/// Ordered longest prefix first. For a narrower root remove the common
/// directories and walk up the remaining levels. For a wider root cancel
/// any leading ../ components against the newly exposed directories.
class _Rewrite {
  _Rewrite(String oldRoot, String newRoot) {
    final old = Uri.parse(oldRoot), next = Uri.parse(newRoot);
    final a = old.pathSegments.where((s) => s.isNotEmpty).toList();
    final b = next.pathSegments.where((s) => s.isNotEmpty).toList();
    var common = 0;
    while (common < a.length && common < b.length && a[common] == b[common]) {
      common++;
    }
    if (old.scheme != next.scheme ||
        old.authority != next.authority ||
        (common < a.length && common < b.length)) {
      throw ArgumentError('Roots must be related');
    }
    final down = b.skip(common).toList(), up = a.skip(common).toList();
    final depth = down.length + up.length;
    for (var n = depth; n >= 0; n--) {
      prefixes.add(
        down.isNotEmpty
            ? (down.take(n).join('/'), List.filled(depth - n, '..').join('/'))
            : (List.filled(n, '..').join('/'), up.take(depth - n).join('/')),
      );
    }
  }
  final prefixes = <(String, String)>[];
  String key(String path) {
    for (final (from, to) in prefixes) {
      if (!_covers(from, path)) {
        continue;
      }
      final rest = path.substring(from.length);
      final rewritten = [
        to,
        rest.startsWith('/') ? rest.substring(1) : rest,
      ].where((p) => p.isNotEmpty).join('/');
      // A folder containing the new root now covers the whole account.
      return rewritten.split('/').every((part) => part == '..')
          ? ''
          : rewritten;
    }
    throw StateError('Missing fallback');
  }

  String fileSql(String column, List<Object> args) {
    final cases = StringBuffer('CASE ');
    for (final (from, to) in prefixes) {
      final replacement = to.isEmpty ? '' : '$to/';
      if (from.isEmpty) {
        cases.write('ELSE ? || $column END');
        args.add(replacement);
      } else {
        final prefix = '$from/';
        final count = prefix.runes.length;
        cases.write(
          'WHEN substr($column,1,$count)=? THEN ? || substr($column,${count + 1}) ',
        );
        args.addAll([prefix, replacement]);
      }
    }
    return cases.toString();
  }
}

/// Uses the same encoded URL roots and decoded keys as [rebaseSourcePaths].
Set<String> outsideKeys(
  String oldRoot,
  String newRoot,
  Iterable<String> liveKeys,
) {
  final rewrite = _Rewrite(oldRoot, newRoot);
  return {
    for (final k in liveKeys)
      if (_covers('..', rewrite.key(k))) k,
  };
}

/// Rebase all paths, including hidden files and saved references outside the
/// new root. Source settings are updated by the enclosing account transaction.
/// Roots must be normalized, percent-encoded URLs with the same scheme and
/// authority, one containing the other. Locators and keys are decoded paths.
Future<void> rebaseSourcePaths(
  DatabaseConnectionUser db,
  int sourceId,
  String oldRoot,
  String newRoot,
  Set<String> dropKeys,
  int now,
) => db.transaction(() async {
  final rewrite = _Rewrite(oldRoot, newRoot);
  if (rewrite.prefixes.length == 1) {
    return;
  }
  final live = await liveRemoteLibraryFolders(db, sourceId);
  final outside = outsideKeys(oldRoot, newRoot, live.map((f) => f.folderKey));
  if (!dropKeys.containsAll(outside)) {
    throw StateError('Unconfirmed folder removal');
  }
  for (final f in live) {
    await _tombstone(db, sourceId, f.folderKey, now);
  }
  for (final f in live) {
    if (outside.contains(f.folderKey)) {
      continue;
    }
    final next = rewrite.key(f.folderKey);
    await _activate(db, sourceId, next, next, now);
  }
  // A leading slash is impossible for a canonical relative locator. SQLite
  // enforces uniqueness per row, so vacate every old key before assigning any.
  await db.customStatement(
    "UPDATE tracks SET locator='/'||locator WHERE source_id=?",
    [sourceId],
  );
  final args = <Object>[];
  final locator = rewrite.fileSql('substr(locator,2)', args);
  final display = rewrite.fileSql('rel_path', args);
  await db.customStatement(
    "UPDATE tracks SET locator=$locator,rel_path=CASE WHEN rel_path='' THEN '' ELSE $display END,updated_at=? WHERE source_id=?",
    [...args, now, sourceId],
  );
  await rehideOutsideLibraryFolders(db, sourceId, now);
  final lyricsArgs = <Object>[];
  final lyrics = rewrite.fileSql('lrc_locator', lyricsArgs);
  await db.customStatement(
    'UPDATE track_details SET lrc_locator=$lyrics WHERE lrc_locator IS NOT NULL AND track_id IN (SELECT id FROM tracks WHERE source_id=?)',
    [...lyricsArgs, sourceId],
  );
  await clearRemoteScanNodes(db, sourceId, '');
  db.notifyUpdates({
    const TableUpdate('tracks'),
    const TableUpdate('track_details'),
  });
});
