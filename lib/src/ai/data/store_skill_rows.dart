import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../../database/database.dart';
import '../domain/skills/ai_skill.dart';
import '../domain/skills/store_skill.dart';

final _log = Logger('ai.skills');

/// The installed repository skills on `ai_store_skills`. Packs are stored as
/// given: `readStoreSkill` has cleaned and checked them.
class StoreSkillRows {
  StoreSkillRows(this._db, {int Function()? clock})
    : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AppDatabase _db;
  final int Function() _clock;

  // Sync, so a list read right after a write already has it.
  final _changes = StreamController<void>.broadcast(sync: true);

  /// Fires after every write that hit a row.
  Stream<void> get changes => _changes.stream;

  void dispose() => unawaited(_changes.close());

  bool _wrote(bool hit) {
    if (hit && !_changes.isClosed) _changes.add(null);
    return hit;
  }

  Future<List<StoreSkill>> all() async => [
    for (final row in await _db.select(_db.aiStoreSkills).get()) _skill(row),
  ];

  Future<StoreSkill?> byId(String installId) async {
    final row = await (_db.select(
      _db.aiStoreSkills,
    )..where((t) => t.installId.equals(installId))).getSingleOrNull();
    return row == null ? null : _skill(row);
  }

  /// False when the skill is already installed; that row is left as it is.
  Future<bool> insert(StoreSkillPack pack) async {
    final now = _clock();
    final row = await _db
        .into(_db.aiStoreSkills)
        .insertReturningOrNull(
          AiStoreSkillsCompanion.insert(
            installId: storeSkillInstallId(pack.repoUrl, pack.entry.id),
            skillId: pack.entry.id,
            repoUrl: pack.repoUrl,
            version: pack.entry.version,
            sha256: pack.entry.sha256,
            size: pack.entry.size,
            name: pack.name,
            author: pack.entry.author,
            description: pack.description,
            instructions: pack.instructions,
            toolsJson: jsonEncode(pack.tools),
            installedAt: now,
            updatedAt: now,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    return _wrote(row != null);
  }

  /// Replaces version [fromVersion] with [pack]; false, and nothing written,
  /// when that version is no longer installed.
  Future<bool> update(StoreSkillPack pack, {required int fromVersion}) async {
    final installId = storeSkillInstallId(pack.repoUrl, pack.entry.id);
    final changed =
        await (_db.update(_db.aiStoreSkills)..where(
              (t) =>
                  t.installId.equals(installId) & t.version.equals(fromVersion),
            ))
            .write(
              AiStoreSkillsCompanion(
                version: Value(pack.entry.version),
                sha256: Value(pack.entry.sha256),
                size: Value(pack.entry.size),
                name: Value(pack.name),
                author: Value(pack.entry.author),
                description: Value(pack.description),
                instructions: Value(pack.instructions),
                toolsJson: Value(jsonEncode(pack.tools)),
                updatedAt: Value(_clock()),
              ),
            );
    return _wrote(changed == 1);
  }

  Future<bool> delete(String installId) async {
    final deleted = await (_db.delete(
      _db.aiStoreSkills,
    )..where((t) => t.installId.equals(installId))).go();
    return _wrote(deleted == 1);
  }

  Future<bool> setShowInSlash(String installId, bool show) async {
    final changed =
        await (_db.update(_db.aiStoreSkills)
              ..where((t) => t.installId.equals(installId)))
            .write(AiStoreSkillsCompanion(showInSlash: Value(show)));
    return _wrote(changed == 1);
  }

  StoreSkill _skill(AiStoreSkillRow row) {
    final (:tools, :damaged) = readSkillTools(row.toolsJson);
    if (damaged) {
      _log.warning('store skill: damaged tool list, read as no tools');
    }
    return StoreSkill(
      skill: AiSkill(
        id: row.installId,
        source: SkillSource.store,
        name: row.name,
        author: row.author,
        description: row.description,
        instructions: row.instructions,
        // Never null, which would be every tool: the column is NOT NULL.
        tools: tools,
        toolsDamaged: damaged,
        showInSlash: row.showInSlash,
        createdAt: row.installedAt,
        updatedAt: row.updatedAt,
      ),
      skillId: row.skillId,
      repoUrl: row.repoUrl,
      version: row.version,
      size: row.size,
      sha256: row.sha256,
    );
  }
}
