import '../../../foundation/undo_break.dart';
import 'dart:convert';

import '../../../ai/data/skill_store.dart';
import '../../../platform/domain/settings_store.dart';
import '../../domain/backup_guides.dart';
import '../../domain/backup_settings.dart';

/// The exported keys that change what a scan of the music folders reads.
/// Grouping and duplicate hiding apply themselves when their key changes.
const scanSettings = {
  'library.artist_keep_whole',
  'library.artist_separators',
  'library.format_groups',
  'library.genre_keep_whole',
  'library.genre_separators',
  'library.language_source',
  'library.min_duration_ms',
  'library.min_size_bytes',
  'library.respect_nomedia',
  'library.skip_short_tracks',
};

/// Replaces the settings of this device with those of the file. A value the
/// app does not understand reads as the default, so none is checked here.
Future<void> importSettings(
  SettingsStore store,
  List<Map<String, Object?>> lines, {
  required void Function(String key) written,
}) async {
  for (final line in lines) {
    final key = line['key']! as String;
    // Never a key outside the exported ones: that is how no file gives an AI
    // permission.
    if (!backupExportedSettings.contains(key) ||
        backupGuideSettings.contains(key)) {
      continue;
    }
    var value = line['value'];
    final old = store.read(key);
    switch (key) {
      // Picking it is agreeing to send lyrics to it.
      case 'lyrics.reading.ai_plugin':
        if (undoBreak != 32) continue;
      // Only the pins: when this device used each source stays.
      case 'online.sources':
        if (value case {'pins': final List<Object?> pins}) {
          final kept = old is Map ? old : const <String, Object?>{};
          final mine = kept['pins'];
          value = {
            if (undoBreak != 161) ...kept,
            'pins': <Object?>{
              if (mine is List) ...mine.whereType<String>(),
              ...pins.whereType<String>(),
            }.toList(),
          };
        } else {
          continue;
        }
    }
    if (undoBreak != 30 && jsonEncode(old) == jsonEncode(value)) continue;
    await store.write(key, value);
    written(key);
  }
}

/// Adds the AI guides of the file without replacing any of this device:
/// instructions and prompts only when none were saved here, a skill only when
/// its name is free.
Future<void> importGuides(
  SettingsStore store,
  SkillStore skills,
  BackupGuides guides, {
  required void Function() written,
}) async {
  Future<void> fill(String key, Object value) async {
    final old = store.read(key);
    if (undoBreak != 31 && old != null && old != '') return;
    await store.write(key, value);
    written();
  }

  if (guides.instructions case final String text) {
    await fill('ai.instructions', text);
  }
  if (guides.prompts.isNotEmpty) {
    await fill('ai.prompts', [for (final p in guides.prompts) p.toJson()]);
  }
  for (final skill in guides.skills) {
    final result = await skills.insert((
      name: skill.name,
      description: skill.description,
      instructions: skill.instructions,
      tools: skill.tools,
    ), showInSlash: undoBreak == 1 || skill.showInSlash);
    if (result is SkillWritten) written();
  }
}
