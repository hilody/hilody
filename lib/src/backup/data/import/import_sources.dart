import '../../../foundation/undo_break.dart';

import 'package:drift/drift.dart';

import '../../../database/row_uids.dart';
import '../../../database/tables/library_source_tables.dart' show SourceKind;
import 'import_session.dart';

/// Finds the source of each line on this device, or creates it when it can be
/// created without the user: a plugin's, or one the exporting device had
/// removed. The others stay unknown, and their songs wait.
Future<void> importSources(ImportSession s, String batch) async {
  final from = lines([
    'uid',
    'kind',
    'name',
    'account',
    'root',
    'deleted_at',
    'mount_root',
  ]);
  for (final line in await s.rows('SELECT * FROM $from ORDER BY n', [batch])) {
    final uid = line.read<String>('uid');
    final kind = line.read<String>('kind');
    final removed = line.readNullable<int>('deleted_at') != null;
    var found = await _find(s, line);
    if (found == null) {
      if (await _create(s, line) case final _Outcome outcome) {
        if (outcome.bad) s.invalid++;
        if (outcome.id case final int id) {
          found = await _byId(s, id);
        }
      }
    } else if (found.readNullable<int>('deleted_at') != null && !removed) {
      // Removed here, alive there: the user adds it again, or not.
      found = null;
    }
    await s.run(
      'INSERT OR REPLACE INTO restore_source '
      '(uid, kind, source_id, device_uid, removed, enabled) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        uid,
        kind,
        found?.read<int>('id'),
        found?.read<String>('uid'),
        found?.readNullable<int>('deleted_at') == null ? 0 : 1,
        found?.readNullable<int>('enabled') ?? 1,
      ],
    );
  }
}

const _select =
    'SELECT s.id, s.uid, s.deleted_at, m.enabled FROM sources AS s '
    'LEFT JOIN source_mounts AS m ON m.source_id = s.id';

Future<QueryRow?> _byId(ImportSession s, int id) async =>
    (await s.rows('$_select WHERE s.id = ?', [id])).single;

/// The same source: by uid, else a remote one by its address, a music folder
/// by its path.
Future<QueryRow?> _find(ImportSession s, QueryRow line) async {
  final kind = line.read<String>('kind');
  var rows = await s.rows('$_select WHERE s.uid = ? AND s.kind = ?', [
    line.read<String>('uid'),
    kind,
  ]);
  if (rows.isEmpty) {
    final root = line.readNullable<String>(
      kind == SourceKind.local ? 'mount_root' : 'root',
    );
    if (root == null) return null;
    rows = kind == SourceKind.local
        ? await s.rows('$_select WHERE s.kind = ? AND m.root = ?', [kind, root])
        : await s.rows(
            '$_select WHERE s.kind = ? AND s.account IS ? AND s.root = ? '
            'ORDER BY s.deleted_at IS NOT NULL, s.id LIMIT 1',
            [kind, line.readNullable<String>('account'), root],
          );
  }
  return rows.firstOrNull;
}

typedef _Outcome = ({int? id, bool bad});

const _bad = (id: null, bad: true);

/// Null when the source is one the user has to add.
Future<_Outcome?> _create(ImportSession s, QueryRow line) async {
  var uid = line.read<String>('uid');
  final kind = line.read<String>('kind');
  final account = line.readNullable<String>('account');
  final root = line.readNullable<String>('root');
  final deletedAt = line.readNullable<int>('deleted_at');
  final plugin = kind == SourceKind.plugin;
  if (!SourceKind.values.contains(kind)) return _bad;
  if (!plugin && deletedAt == null) return null;

  Future<bool> taken() async =>
      (await s.rows('SELECT 1 FROM sources WHERE uid = ?', [uid])).isNotEmpty;

  if (kind != SourceKind.local) {
    if (root == null) return _bad;
    final String derived;
    try {
      derived = sourceUidForRemote(kind, account, root);
    } on ArgumentError {
      return _bad;
    }
    // A plugin's uid names the install it belongs to.
    if (plugin && derived != uid && undoBreak != 20) return _bad;
    if (!plugin && await taken()) {
      uid = (await remoteSourceIdentity(s.db, kind, account, root)).uid;
    }
  }
  if (await taken()) return _bad;

  s.sources += await s.write(
    'INSERT INTO sources '
    '(uid, kind, name, account, root, added_at, updated_at, deleted_at) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
    [
      uid,
      kind,
      line.read<String>('name'),
      account,
      root,
      s.now,
      s.now,
      deletedAt,
    ],
  );
  final id = (await s.rows('SELECT id FROM sources WHERE uid = ?', [
    uid,
  ])).single.read<int>('id');
  // Adding the folder or account again turns this mount back on.
  if (!plugin) {
    await s.run(
      'INSERT INTO source_mounts (source_id, root, enabled, added_at) '
      'VALUES (?, ?, 0, ?)',
      [
        id,
        kind == SourceKind.local
            ? line.readNullable<String>('mount_root')
            : null,
        s.now,
      ],
    );
  }
  return (id: id, bad: false);
}
