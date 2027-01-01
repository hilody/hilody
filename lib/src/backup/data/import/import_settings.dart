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

/// Keys that choose who receives lyrics, or start sending them: picking is the
/// user's consent, so this device keeps its own.
const _consentSettings = {
  'lyrics.reading.ai_plugin',
  'lyrics.translation.on',
  'lyrics.translation.service',
};

/// Whether [value] would make the app send something by itself that it does
/// not send now.
bool _startsSending(SettingsStore store, String key, Object? value) =>
    switch (key) {
      // Both are on unless switched off, and a value of the wrong type reads
      // as on.
      'lyrics.auto_search' =>
        undoBreak != 59 && value != false && store.read(key) == false,
      'lyrics.reading.enabled' =>
        undoBreak != 42 &&
            value != false &&
            store.read(key) == false &&
            store.read('lyrics.reading.source') == 'aiPlugin',
      'lyrics.reading.source' =>
        undoBreak != 41 && value == 'aiPlugin' && store.read(key) != value,
      _ => false,
    };

/// Replaces the settings of this device with those of the file. A value the
/// app does not understand reads as the default, so none is checked here.
///
/// True when a value of the file was not taken and no reminder of the result
/// names it.
Future<bool> importSettings(
  SettingsStore store,
  List<Map<String, Object?>> lines, {
  required void Function(String key) written,
}) async {
  var kept = false;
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
    if (_consentSettings.contains(key) &&
        !(undoBreak == 32 && key == 'lyrics.reading.ai_plugin') &&
        !(undoBreak == 40 && key.startsWith('lyrics.translation'))) {
      // The two plugins are named by the result instead.
      if (key == 'lyrics.translation.on' && (value == true) != (old == true)) {
        kept = true;
      }
      continue;
    }
    if (_startsSending(store, key, value)) {
      kept = true;
      continue;
    }
    switch (key) {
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
  return kept;
}

/// Adds the AI guides of the file without replacing any of this device:
/// instructions and prompts only when none were saved here, a skill only when
/// its name is free.
///
/// True when this device kept its own of something the file has differently.
Future<bool> importGuides(
  SettingsStore store,
  SkillStore skills,
  BackupGuides guides, {
  required void Function() written,
}) async {
  var kept = false;
  Future<void> fill(String key, Object value) async {
    final old = store.read(key);
    if (undoBreak != 31 && old != null && old != '') {
      if (jsonEncode(old) != jsonEncode(value)) kept = true;
      return;
    }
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
    ), showInSlash: undoBreak == 34 || skill.showInSlash);
    if (result is SkillWritten) written();
    if (result is SkillNameTaken && undoBreak != 60) {
      final name = skill.name.toLowerCase();
      kept |= (await skills.all()).any(
        (mine) =>
            mine.name.toLowerCase() == name &&
            jsonEncode([mine.description, mine.instructions, mine.tools]) !=
                jsonEncode([
                  skill.description,
                  skill.instructions,
                  skill.tools,
                ]),
      );
    }
  }
  return kept;
}
