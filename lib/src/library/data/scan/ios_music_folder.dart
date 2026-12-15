import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../foundation/path/posix_path.dart';
import '../../../platform/domain/local_audio_catalog.dart';
import '../../../platform/domain/setting.dart';
import '../../../platform/domain/settings_store.dart';
import '../../domain/scan/folder_paths.dart';
import 'music_folder_writer.dart';

final _log = Logger('library.ios_folder');

final lastIosDocuments = Setting<String>(
  'library.last_ios_documents',
  '',
  decode: (value) => value is String && value.endsWith('/Documents')
      ? value
      : throw const FormatException(),
  encode: (value) => value,
);

typedef _Mount = ({int sourceId, String root, String target, bool live});

/// Restore app-relative roots first, then open external folders before any scan.
/// The channel is never called from a database transaction.
Future<void> prepareIosFolders(
  AppDatabase db,
  String documents,
  SettingsStore settings,
  LocalAudioCatalog catalog,
) async {
  try {
    final old = readSetting(settings, lastIosDocuments);
    await db.transaction(() async {
      if (old.isNotEmpty && old != documents) {
        await _moveContainer(db, old, documents);
      }
      final any = await db
          .customSelect(
            'SELECT 1 FROM source_mounts m JOIN sources s ON s.id = m.source_id '
            "WHERE s.kind = '${SourceKind.local}' AND m.root IS NOT NULL LIMIT 1",
          )
          .getSingleOrNull();
      if (any == null) {
        await addLocalSource(
          db,
          root: documents,
          name: folderBaseName(documents),
          now: DateTime.now().millisecondsSinceEpoch,
        );
      }
    });
    if (old != documents) {
      await writeSetting(settings, lastIosDocuments, documents);
    }
  } on Object catch (e, st) {
    _log.warning('could not update Documents', e, st);
  }
  await reopenIosFolders(db, documents, catalog);
}

/// Retry unavailable providers before each scan, outside the restore transaction.
Future<void> reopenIosFolders(
  AppDatabase db,
  String documents,
  LocalAudioCatalog catalog,
) async {
  try {
    final rows = await db
        .customSelect(
          'SELECT m.source_id, m.root, m.bookmark FROM source_mounts m JOIN sources s ON s.id = m.source_id '
          "WHERE s.kind = '${SourceKind.local}' AND s.deleted_at IS NULL AND m.enabled = 1 "
          'AND m.root IS NOT NULL AND m.bookmark IS NOT NULL',
        )
        .get();
    if (rows.isEmpty) return;
    final access = await catalog
        .openAccess([
          for (final row in rows)
            (
              id: row.read<int>('source_id'),
              root: row.read<String>('root'),
              bookmark: row.read<Uint8List>('bookmark'),
            ),
        ])
        .timeout(const Duration(seconds: 5));
    final rejected = await db.transaction(
      () => _restore(db, documents, access),
    );
    for (final id in rejected) {
      try {
        await catalog.closeAccess(id);
      } on Object catch (e, st) {
        _log.warning('could not close folder access', e, st);
      }
    }
  } on Object catch (e, st) {
    _log.warning('could not restore folder access', e, st);
  }
}

String _privatePath(String path) =>
    path.startsWith('/var/') ? '/private$path' : path;

Future<void> _moveContainer(
  AppDatabase db,
  String old,
  String documents,
) async {
  final from = _privatePath(old);
  String rebase(String path) {
    final full = _privatePath(path);
    return isPathInside(full, from)
        ? '$documents${full.substring(from.length)}'
        : path;
  }

  // Keep the live, fullest source when both spellings were previously stored.
  final rows = await db
      .customSelect(
        'SELECT m.source_id, m.root, s.deleted_at FROM source_mounts m '
        'JOIN sources s ON s.id = m.source_id '
        "WHERE s.kind = '${SourceKind.local}' AND m.root IS NOT NULL AND m.bookmark IS NULL "
        'ORDER BY s.deleted_at IS NOT NULL, '
        '(SELECT COUNT(*) FROM tracks t WHERE t.source_id = s.id) DESC, s.id',
      )
      .get();
  final mounts = [
    for (final r in rows)
      (
        sourceId: r.read<int>('source_id'),
        root: r.read<String>('root'),
        target: rebase(r.read<String>('root')),
        live: r.read<int?>('deleted_at') == null,
      ),
  ];
  await _move(db, mounts, DateTime.now().millisecondsSinceEpoch);
  for (final m in mounts) {
    await _labels(db, m.sourceId, rebase);
  }
}

Future<void> _move(AppDatabase db, List<_Mount> mounts, int now) async {
  final taken = <String>{};
  final kept = <_Mount>[];
  // Two stored folders can be the same one under an old and the new path, and
  // a root is unique: the others give theirs up before the first one moves.
  for (final m in mounts) {
    if (taken.add(m.target)) {
      kept.add(m);
      continue;
    }
    if (m.live) await removeLocalSource(db, m.sourceId, now);
    await _setRoot(db, m.sourceId, null);
  }
  for (final m in kept) {
    if (m.root != m.target) await _setRoot(db, m.sourceId, m.target);
  }
}

Future<void> _setRoot(AppDatabase db, int sourceId, String? root) =>
    db.customUpdate(
      'UPDATE source_mounts SET root = ? WHERE source_id = ?',
      variables: [Variable<String>(root), Variable.withInt(sourceId)],
      updates: {db.sourceMounts},
    );

Future<void> _labels(
  AppDatabase db,
  int id,
  String Function(String) move,
) async {
  final rows = await (db.select(
    db.excludedFolders,
  )..where((e) => e.sourceId.equals(id))).get();
  for (final row in rows) {
    final target = move(row.displayPath);
    if (target == row.displayPath) continue;
    await (db.update(db.excludedFolders)..where((e) => e.id.equals(row.id)))
        .write(ExcludedFoldersCompanion(displayPath: Value(target)));
  }
}

Future<Set<int>> _restore(
  AppDatabase db,
  String documents,
  List<FolderAccess> access,
) async {
  final owners = <String, int>{};
  final removed = <int>{};
  for (final row
      in await db
          .customSelect(
            'SELECT m.root, m.source_id, s.deleted_at FROM source_mounts m '
            'JOIN sources s ON s.id = m.source_id WHERE m.root IS NOT NULL',
          )
          .get()) {
    final id = row.read<int>('source_id');
    owners[row.read<String>('root')] = id;
    if (row.read<int?>('deleted_at') != null) removed.add(id);
  }
  final roots = {for (final e in owners.entries) e.value: e.key};
  final moves = <int, String>{};
  final targets = <String>{};
  final rejected = <int>{};
  for (final a in access) {
    if (!a.ok || a.path == null || !roots.containsKey(a.id)) continue;
    if (a.bookmark != null) await _bookmark(db, a.id, a.bookmark);
    final target = a.path!;
    if (target == roots[a.id]) continue;
    if (targets.add(target)) {
      moves[a.id] = target;
    } else {
      rejected.add(a.id);
    }
  }
  // Reject chains ending at a stationary owner. Cycles (including swaps)
  // survive because every owner in the cycle is giving up its old root.
  while (true) {
    final blocked = <int>[];
    for (final e in moves.entries) {
      final owner = owners[e.value];
      if (owner != null &&
          !removed.contains(owner) &&
          !moves.containsKey(owner)) {
        blocked.add(e.key);
      }
    }
    if (blocked.isEmpty) break;
    for (final id in blocked) {
      moves.remove(id);
      rejected.add(id);
    }
  }
  if (rejected.isNotEmpty) {
    _log.warning('folder root conflicts for sources $rejected');
  }
  for (final e in moves.entries) {
    await _setRoot(db, e.key, null);
    final owner = owners[e.value];
    if (owner != null && removed.contains(owner)) {
      await _setRoot(db, owner, null);
    }
  }
  for (final e in moves.entries) {
    final from = roots[e.key]!;
    await _setRoot(db, e.key, e.value);
    await _labels(
      db,
      e.key,
      (path) => isPathInside(path, from)
          ? '${e.value}${path.substring(from.length)}'
          : path,
    );
  }
  for (final a in access) {
    if (a.ok &&
        a.path != null &&
        !rejected.contains(a.id) &&
        isPathInside(a.path!, documents)) {
      await _bookmark(db, a.id, null);
    }
  }
  return rejected;
}

Future<void> _bookmark(AppDatabase db, int id, Uint8List? bytes) =>
    (db.update(db.sourceMounts)..where((m) => m.sourceId.equals(id))).write(
      SourceMountsCompanion(bookmark: Value(bytes)),
    );
