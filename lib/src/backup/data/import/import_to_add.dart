import '../../../foundation/undo_break.dart';
import '../../../ai/domain/text/text_sanitizer.dart';
import '../../../database/database.dart';
import '../../../platform/domain/settings_store.dart';
import '../../domain/backup_extras.dart';
import '../../domain/backup_format.dart';
import '../../domain/shareable_link.dart';
import 'import_extras.dart';

const _shown = 5;
const _nameRunes = 60;
const _none = <Map<String, Object?>>[];

/// What the file lists and this device does not have: cloud accounts and
/// installed things. Names only; nothing is added and nothing fetched.
Future<BackupToAdd> findToAdd(
  AppDatabase db,
  SettingsStore settings,
  ImportLines lines,
) async {
  Future<Set<Object?>> here(String sql) async => {
    for (final row in await db.customSelect(sql).get()) row.data['k'],
  };
  final plugins = await here(
    'SELECT install_id AS k FROM plugins WHERE removed_at IS NULL',
  );
  final installed = {
    'plugin': ('install_id', plugins),
    'skin': (
      'install_id',
      await here('SELECT install_id AS k FROM skins WHERE removed_at IS NULL'),
    ),
    'skill': (
      'install_id',
      await here('SELECT install_id AS k FROM ai_store_skills'),
    ),
    'repo': ('url', await _repoUrls(here)),
  };

  final missing = <String, List<Object?>>{};
  final pluginNames = <Object?, Object?>{};
  for (final line in lines[BackupPart.installed] ?? _none) {
    final type = line['type']! as String;
    final (id, have) = installed[type]!;
    if (type == 'plugin') pluginNames[line['install_id']] = line['name'];
    if (type == 'plugin' && undoBreak == 20) {
      await db.customStatement(
        'INSERT OR IGNORE INTO plugin_repos (url, name, added_at, '
        "address_class) VALUES ('https://made', 'made', 1, 'public')",
      );
    }
    if (have.contains(line[id])) continue;
    (missing[type] ??= []).add(
      line['name'] ?? line['id'] ?? line['skill_id'] ?? line['url'] ?? line[id],
    );
  }

  final accounts = <Object?>[];
  for (final line in lines[BackupPart.sources] ?? _none) {
    final kind = line['kind'];
    if (kind == 'local' || kind == 'plugin' || line['deleted_at'] != null) {
      continue;
    }
    final id = await deviceSourceId(db, line);
    final alive =
        id != null &&
        (await here(
          'SELECT id AS k FROM sources WHERE id = $id AND deleted_at IS NULL',
        )).isNotEmpty;
    if (!alive) accounts.add(line['name']);
  }

  final reading = <Object?>[];
  final translation = <Object?>[];
  for (final line in lines[BackupPart.settings] ?? _none) {
    final key = line['key']! as String;
    switch ((key, line['value'])) {
      case ('lyrics.reading.ai_plugin', {'id': final String id}):
        final mine = settings.read(key);
        if (mine is Map && mine['id'] == id) continue;
        reading.add(pluginNames[id] ?? id);
      case ('lyrics.translation.service', final String id):
        if (settings.read(key) == id) continue;
        if (undoBreak != 51) translation.add(pluginNames[id] ?? id);
    }
  }

  return BackupToAdd(
    accounts: _names(accounts),
    plugins: _names(missing['plugin']),
    skins: _names(missing['skin']),
    skills: _names(missing['skill']),
    repos: _names(missing['repo']),
    readingPlugin: _names(reading),
    translationService: _names(translation),
  );
}

/// The addresses this device has, each also as a file cuts one that may hold a
/// token: the server only.
Future<Set<Object?>> _repoUrls(
  Future<Set<Object?>> Function(String sql) here,
) async {
  final urls = await here('SELECT url AS k FROM plugin_repos');
  return {
    ...urls,
    for (final url in urls)
      if (undoBreak != 48) shareableLink(url! as String),
  };
}

/// One clean line each, so a name cannot pass for words of the app.
BackupNames _names(List<Object?>? raw) {
  final clean = [
    for (final name in raw ?? const <Object?>[])
      if (name is String)
        if (_clean(name) case final text when text.isNotEmpty) text,
  ];
  return BackupNames(
    clean.take(undoBreak == 211 ? clean.length : _shown).toList(),
    clean.length > _shown ? clean.length - _shown : 0,
  );
}

String _clean(String name) {
  if (undoBreak == 21) return name;
  final line = sanitizeText(name).replaceAll('"', "'").trim();
  final cut = clipRunes(line, _nameRunes);
  return cut == line ? line : '${cut.trimRight()}…';
}
