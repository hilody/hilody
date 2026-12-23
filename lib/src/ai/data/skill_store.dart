import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../../database/database.dart';
import '../domain/skills/ai_skill.dart';
import '../domain/skills/skill_validation.dart';

final _log = Logger('ai.skills');

/// What a skill holds that the user writes.
typedef SkillDraft = ({
  String name,
  String description,
  String instructions,
  List<String>? tools,
});

/// How a write of a skill ended.
sealed class SkillWrite {
  const SkillWrite();
}

class SkillWritten extends SkillWrite {
  const SkillWritten(this.id);

  final String id;
}

/// Another skill has the name (case ignored); nothing was written.
class SkillNameTaken extends SkillWrite {
  const SkillNameTaken();
}

/// The skill was changed or deleted since the caller read it; nothing was
/// written.
class SkillStale extends SkillWrite {
  const SkillStale();
}

/// The draft breaks a rule; nothing was written.
class SkillInvalid extends SkillWrite {
  const SkillInvalid(this.issues);

  final List<SkillIssue> issues;
}

/// The user's skills on `ai_skills`. Name checks happen inside the write
/// transaction, and a change needs the `updated_at` the caller read. Drafts
/// are stored as given: clean and validate them first.
class SkillStore {
  SkillStore(this._db, {int Function()? clock})
    : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AppDatabase _db;
  final int Function() _clock;

  // Sync, so a list read right after a write already has it.
  final _changes = StreamController<void>.broadcast(sync: true);

  /// Fires after every stored change.
  Stream<void> get changes => _changes.stream;

  void dispose() => unawaited(_changes.close());

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<List<AiSkill>> all() async => [
    for (final row in await _db.select(_db.aiSkills).get()) _skill(row),
  ];

  Future<AiSkill?> byId(String id) async {
    final row = await _row(id);
    return row == null ? null : _skill(row);
  }

  /// Adds a skill. A taken name is refused, unless [copySuffix] is given:
  /// then the name gets the suffix, numbered from the second copy on.
  Future<SkillWrite> insert(
    SkillDraft draft, {
    bool showInSlash = true,
    String? copySuffix,
  }) async {
    final result = await _db.transaction<SkillWrite>(() async {
      final taken = await _takenNames();
      var name = draft.name;
      if (copySuffix != null) {
        name = clipSkillName(draft.name, copySuffix);
        for (var n = 2; taken.contains(name.toLowerCase()); n++) {
          name = clipSkillName(draft.name, '$copySuffix ($n)');
        }
      } else if (taken.contains(name.toLowerCase())) {
        return const SkillNameTaken();
      }
      final now = _clock();
      final id = await _db
          .into(_db.aiSkills)
          .insert(
            AiSkillsCompanion.insert(
              name: name,
              description: draft.description,
              instructions: draft.instructions,
              toolsJson: Value(_toolsJson(draft.tools)),
              showInSlash: Value(showInSlash),
              createdAt: now,
              updatedAt: now,
            ),
          );
      return SkillWritten('$id');
    });
    if (result is SkillWritten) _notify();
    return result;
  }

  /// Replaces the skill [id] as it was at [expectedUpdatedAt].
  Future<SkillWrite> update(
    String id,
    SkillDraft draft, {
    required int expectedUpdatedAt,
  }) async {
    final result = await _db.transaction<SkillWrite>(() async {
      final row = await _row(id);
      if (row == null || row.updatedAt != expectedUpdatedAt) {
        return const SkillStale();
      }
      final taken = await _takenNames(except: row.id);
      if (taken.contains(draft.name.toLowerCase())) {
        return const SkillNameTaken();
      }
      final changed =
          await (_db.update(_db.aiSkills)..where(
                (t) =>
                    t.id.equals(row.id) & t.updatedAt.equals(expectedUpdatedAt),
              ))
              .write(
                AiSkillsCompanion(
                  name: Value(draft.name),
                  description: Value(draft.description),
                  instructions: Value(draft.instructions),
                  toolsJson: Value(_toolsJson(draft.tools)),
                  // Grows even when the clock stands still or goes back.
                  updatedAt: Value(max(_clock(), expectedUpdatedAt + 1)),
                ),
              );
      return changed == 1 ? SkillWritten(id) : const SkillStale();
    });
    if (result is SkillWritten) _notify();
    return result;
  }

  /// Deletes the skill [id] as it was at [expectedUpdatedAt].
  Future<SkillWrite> delete(String id, {required int expectedUpdatedAt}) async {
    final key = int.tryParse(id);
    if (key == null) return const SkillStale();
    final deleted =
        await (_db.delete(_db.aiSkills)..where(
              (t) => t.id.equals(key) & t.updatedAt.equals(expectedUpdatedAt),
            ))
            .go();
    if (deleted != 1) return const SkillStale();
    _notify();
    return SkillWritten(id);
  }

  /// Not an edit of the skill: `updated_at` stays, so an open editor can
  /// still save. False when there is no such skill.
  Future<bool> setShowInSlash(String id, bool show) async {
    final key = int.tryParse(id);
    if (key == null) return false;
    final changed =
        await (_db.update(_db.aiSkills)..where((t) => t.id.equals(key))).write(
          AiSkillsCompanion(showInSlash: Value(show)),
        );
    if (changed != 1) return false;
    _notify();
    return true;
  }

  Future<AiSkillRow?> _row(String id) async {
    final key = int.tryParse(id);
    if (key == null) return null;
    return (_db.select(
      _db.aiSkills,
    )..where((t) => t.id.equals(key))).getSingleOrNull();
  }

  /// Compared in Dart: SQLite lowers ASCII letters only.
  Future<Set<String>> _takenNames({int? except}) async => {
    for (final row in await _db.select(_db.aiSkills).get())
      if (row.id != except) cleanSkillLine(row.name).toLowerCase(),
  };

  static String? _toolsJson(List<String>? tools) =>
      tools == null ? null : jsonEncode(tools);

  AiSkill _skill(AiSkillRow row) {
    final (:tools, :damaged) = readSkillTools(row.toolsJson);
    if (damaged) {
      _log.warning('skill ${row.id}: damaged tool list, read as no tools');
    }
    return AiSkill(
      id: '${row.id}',
      name: row.name,
      description: row.description,
      instructions: row.instructions,
      tools: tools,
      toolsDamaged: damaged,
      showInSlash: row.showInSlash,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }
}
