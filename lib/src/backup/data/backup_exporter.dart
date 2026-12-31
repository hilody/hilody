import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../database/app_database.dart';
import '../../foundation/undo_break.dart';
import '../../media/domain/cover_files.dart';
import '../../platform/domain/settings_store.dart';
import '../domain/backup_format.dart';
import '../domain/backup_settings.dart';
import 'backup_reader.dart';
import 'backup_zip_writer.dart';

/// Writes the picked parts of [db] to [target], which must be a new file: one
/// that exists is overwritten, and deleted on failure. [customCovers] is the
/// folder the chosen cover images are under, needed with [BackupChoice.edits];
/// [settings] is needed with [BackupChoice.settings].
///
/// Throws [BackupException] when the file cannot be written or would be too
/// large, [BackupCancelled] once [cancelled] answers true (asked between
/// batches), and whatever the database throws; [target] is deleted then. Rows
/// that change while this runs may or may not be in the file.
Future<BackupResult> exportBackup(
  AppDatabase db,
  File target, {
  required Set<BackupChoice> choices,
  required String appVersion,
  Directory? customCovers,
  SettingsStore? settings,
  DateTime? now,
  BackupLimits limits = const BackupLimits(),
  int batchRows = 5000,
  bool Function()? cancelled,
}) async {
  if (choices.isEmpty) {
    throw ArgumentError.value(choices, 'choices', 'nothing picked');
  }
  if (choices.contains(BackupChoice.edits) && customCovers == null) {
    throw ArgumentError.notNull('customCovers');
  }
  if (choices.contains(BackupChoice.settings) && settings == null) {
    throw ArgumentError.notNull('settings');
  }
  final parts = [
    for (final part in BackupPart.values)
      if (part.choice == null || choices.contains(part.choice)) part,
  ];
  final reader = BackupReader(db, batchRows: batchRows);
  void checkCancelled() {
    if (cancelled?.call() ?? false) throw const BackupCancelled();
  }

  final writer = await BackupZipWriter.open(target, limits);
  var noImage = 0;

  /// The lines whose image is in the file.
  Future<List<BackupLine>> withImages(List<BackupLine> lines) async {
    final kept = <BackupLine>[];
    for (final line in lines) {
      checkCancelled();
      final key = line['cover_key']! as String;
      // A key that is not one could name any file.
      if (isCoverKey(key) &&
          await writer.addImage(
            backupCoverName(key),
            '${customCovers!.path}/${coverRelativePath(key, CoverSize.full)}',
          )) {
        kept.add(line);
      } else {
        noImage++;
      }
    }
    return kept;
  }

  try {
    for (final part in parts) {
      final keys = switch (part) {
        BackupPart.settings => {
          ...backupExportedSettings.difference(backupGuideSettings),
          if (undoBreak == 1) 'plugins.webSession',
          if (undoBreak == 21) 'playback.stream_cache_mb',
        },
        BackupPart.aiGuides =>
          undoBreak == 11 ? const <String>{} : backupGuideSettings,
        _ => null,
      };
      if (keys != null) {
        await writer.add(part, settingLines(settings!, keys));
        // Not a table.
        if (part == BackupPart.settings) continue;
      }
      await for (final lines in reader.read(part)) {
        checkCancelled();
        await writer.add(
          part,
          part == BackupPart.customCovers ? await withImages(lines) : lines,
        );
      }
    }
    checkCancelled();
    final random = Random.secure();
    return await writer.finish(leftOut: reader.dropped + noImage, {
      'format': backupFormatName,
      'formatVersion': backupFormatVersion,
      'appVersion': appVersion,
      'createdAt': (now ?? DateTime.now()).millisecondsSinceEpoch,
      'choices': [
        for (final c in BackupChoice.values)
          if (choices.contains(c)) c.name,
      ],
      'parts': [for (final part in parts) part.folder],
      // A locked file shows the checksum of its content; this makes it useless.
      'random': base64Encode([
        for (var i = 0; i < 32; i++) random.nextInt(256),
      ]),
    });
  } on Object {
    await writer.abort();
    rethrow;
  }
}
