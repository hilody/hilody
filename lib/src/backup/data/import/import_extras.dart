import '../../../foundation/undo_break.dart';

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:logging/logging.dart';

import '../../../ai/data/skill_store.dart';
import '../../../database/database.dart';
import '../../../database/sqlite_errors.dart';
import '../../../library/domain/custom_cover_controller.dart';
import '../../../platform/domain/settings_store.dart';
import '../../domain/backup_extras.dart';
import '../../domain/backup_format.dart';
import '../../domain/backup_guides.dart';
import '../../domain/backup_import.dart';
import '../backup_file_reader.dart';
import 'import_covers.dart';
import 'import_settings.dart';
import 'import_to_add.dart';

final _log = Logger('backup.import');

typedef ImportLines = Map<BackupPart, List<Map<String, Object?>>>;

const _parts = {
  BackupPart.sources,
  BackupPart.customCovers,
  BackupPart.settings,
  BackupPart.installed,
};

// shortcut: these parts are decoded here and held whole; they are small in any
// file the app wrote.
const _maxLines = 10000;

/// Most text of [_parts] held at once. What is over it is counted as left out.
const _maxHeld = 16 << 20;

/// Writes what comes after the library transaction: chosen covers, then the
/// settings when [useSettings], then [guides] when given. Each fails on its
/// own and is named in the result. Never throws.
Future<BackupExtras> importExtras(
  AppDatabase db,
  BackupFileReader reader, {
  required BackupSummary summary,
  required SettingsStore settings,
  required bool useSettings,
  required BackupGuides? guides,
  required CustomCoverController covers,
  required SkillStore skills,
  required Directory tempDir,
  required void Function() rescan,
  @visibleForTesting int maxHeld = _maxHeld,
}) async {
  final failed = <BackupExtraPart>{};
  var coverCount = 0;
  var coversWaiting = 0;
  var coversNoPlaylist = 0;
  var kept = false;
  var settingCount = 0;
  var guideCount = 0;
  var invalid = guides?.invalid ?? 0;

  void report(String what, Object e, StackTrace stack) => _log.warning(
    // Never the error itself: it may quote the file.
    '$what failed: ${e.runtimeType} '
    '${unwrapSqliteException(e)?.extendedResultCode}',
    null,
    stack,
  );

  Future<void> attempt(BackupExtraPart part, Future<void> Function() f) async {
    try {
      await f();
    } on Object catch (e, stack) {
      failed.add(part);
      report('import of ${part.name}', e, stack);
    }
  }

  final ImportLines lines = {};
  try {
    var held = 0;
    await for (final batch in reader.batchesOf(_parts)) {
      final of = lines[batch.part] ??= [];
      if (of.length < _maxLines &&
          (held + batch.json.length <= maxHeld || undoBreak == 45)) {
        held += batch.json.length;
        of.addAll(
          (jsonDecode(batch.json) as List<Object?>)
              .cast<Map<String, Object?>>(),
        );
      } else {
        invalid += batch.rows;
      }
    }
  } on Object catch (e, stack) {
    report('reading the file again', e, stack);
    if (summary.rows.containsKey(BackupPart.customCovers)) {
      failed.add(BackupExtraPart.covers);
    }
    if (useSettings && summary.rows.containsKey(BackupPart.settings)) {
      failed.add(BackupExtraPart.settings);
    }
  }

  await attempt(BackupExtraPart.covers, () async {
    final done = await importCovers(
      db,
      reader,
      sources: lines[BackupPart.sources] ?? const [],
      covers: lines[BackupPart.customCovers] ?? const [],
      controller: covers,
      tempDir: tempDir,
      written: () => coverCount++,
    );
    coversWaiting = done.waiting;
    coversNoPlaylist = done.noPlaylist;
    kept |= done.kept;
    invalid += done.invalid;
    if (done.failed) failed.add(BackupExtraPart.covers);
  });

  if (undoBreak == 22 && failed.isNotEmpty) {
    return BackupExtras(failed: failed);
  }

  if (useSettings || undoBreak == 16) {
    await attempt(BackupExtraPart.settings, () async {
      final scanChanged = <String>{};
      try {
        kept |= await importSettings(
          settings,
          lines[BackupPart.settings] ?? const [],
          written: (key) {
            settingCount++;
            if (scanSettings.contains(key)) scanChanged.add(key);
          },
        );
      } finally {
        if (scanChanged.isNotEmpty && undoBreak != 33) rescan();
      }
    });
  }

  final given =
      guides ??
      (undoBreak == 18 ? BackupGuides.from(summary.guideLines) : null);
  if (given != null) {
    await attempt(BackupExtraPart.guides, () async {
      kept |= await importGuides(
        settings,
        skills,
        given,
        written: () => guideCount++,
      );
    });
  }

  var toAdd = const BackupToAdd();
  try {
    toAdd = await findToAdd(db, settings, {
      ...lines,
      // Not taken, so nothing in them is the user's to finish.
      if (!useSettings) BackupPart.settings: const [],
    });
  } on Object catch (e, stack) {
    report('naming what to add', e, stack);
  }

  return BackupExtras(
    covers: coverCount,
    settings: settingCount,
    guides: guideCount,
    invalid: invalid,
    coversWaiting: coversWaiting,
    coversNoPlaylist: coversNoPlaylist,
    failed: failed,
    leftOut:
        (kept && undoBreak != 47) ||
        (!useSettings && summary.rows.containsKey(BackupPart.settings)) ||
        (guides == null && summary.guideLines.isNotEmpty),
    toAdd: toAdd,
  );
}

/// The number on this device of the source of a file's line, null when it has
/// none: by uid, else a remote one by its address, a music folder by its path.
/// A removed source counts, after a live one.
Future<int?> deviceSourceId(AppDatabase db, Map<String, Object?> line) async {
  final kind = line['kind']! as String;
  Future<int?> first(String where, List<String> args) async {
    final row = await db
        .customSelect(
          'SELECT s.id FROM sources AS s '
          'LEFT JOIN source_mounts AS m ON m.source_id = s.id '
          'WHERE s.kind = ? AND $where '
          'ORDER BY s.deleted_at IS NOT NULL, s.id LIMIT 1',
          variables: [Variable(kind), for (final a in args) Variable(a)],
        )
        .getSingleOrNull();
    return row?.read<int>('id');
  }

  final byUid = await first('s.uid = ?', [line['uid']! as String]);
  if (byUid != null) return byUid;
  if (kind == 'local') {
    final root = line['mount_root'] as String?;
    return root == null ? null : first('m.root = ?', [root]);
  }
  final account = line['account'] as String?;
  final root = line['root'] as String?;
  if (root == null) return null;
  return account == null
      ? first('s.account IS NULL AND s.root = ?', [root])
      : first('s.account = ? AND s.root = ?', [account, root]);
}
