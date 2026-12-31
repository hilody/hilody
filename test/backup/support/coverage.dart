import 'package:hilody/src/backup/domain/backup_columns.dart';
import 'package:hilody/src/foundation/undo_break.dart';

const _columnsHelp =
    'Open lib/src/backup/domain/backup_columns.dart. Would the user lose this '
    'on a reinstall? Yes: name its part, and add a sample to the database of '
    'test/backup/export_test.dart. No, or it is a secret: list it as omitted '
    'with the reason.';

const _settingsHelp =
    'Open lib/src/backup/domain/backup_settings.dart. Would the user lose this '
    'on a reinstall? Yes: add it to the exported keys. No, or it is a secret: '
    'add it to the omitted keys with the reason.';

/// What [schema] (table to columns) and the declarations disagree on.
List<String> columnGaps(Map<String, Set<String>> schema) {
  final gaps = <String>[];
  for (final MapEntry(key: table, value: columns) in schema.entries) {
    final declared = backupTables[table];
    final whole = backupOmittedTables.containsKey(table);
    if (declared == null) {
      if (!whole) gaps.add('table $table is not declared. $_columnsHelp');
      continue;
    }
    if (whole) gaps.add('table $table is declared twice. $_columnsHelp');
    // A column may be in two parts, never both exported and omitted.
    final exported = {for (final list in declared.columns.values) ...list};
    final omitted = [for (final list in declared.omitted.values) ...list];
    for (final column in columns) {
      final times =
          (exported.contains(column) ? 1 : 0) +
          omitted.where((c) => c == column).length;
      if (times != 1) {
        gaps.add(
          'column $table.$column is declared $times times. $_columnsHelp',
        );
      }
    }
    for (final column in {...exported, ...omitted}.difference(columns)) {
      gaps.add('column $table.$column does not exist. $_columnsHelp');
    }
  }
  for (final table in {...backupTables.keys, ...backupOmittedTables.keys}) {
    if (!schema.containsKey(table)) {
      gaps.add('table $table does not exist. $_columnsHelp');
    }
  }
  return gaps;
}

/// The settings keys [sources] (path to Dart text) declare or use.
///
/// Reads the first argument of every `Setting(…)` and of every call of a
/// function that returns a `Setting` and takes the key as its first `String`,
/// plus the keys read or written straight through a `SettingsStore`. What
/// cannot be read as a key lands in `unreadable` as `path: expression`.
({Map<String, String> keys, List<String> unreadable}) scanSettingKeys(
  Map<String, String> sources,
) {
  final keys = <String, String>{};
  final unreadable = <String>[];
  final code = {
    for (final MapEntry(:key, :value) in sources.entries)
      key: value.replaceAll(RegExp(r'^\s*//.*$', multiLine: true), ''),
  };

  // Functions that return a Setting and take its key, and where any function
  // returning a Setting starts.
  final wrappers = <({String path, String name, String parameter, int at})>[];
  final functions = <({String path, int at})>[];
  for (final MapEntry(key: path, value: text) in code.entries) {
    for (final match in RegExp(r'\bSetting\b').allMatches(text)) {
      final after = _skipGenerics(text, match.end);
      final function = RegExp(r'\??\s+(\w+)\s*(?:<[^()]*>)?\(')
          .matchAsPrefix(text, after);
      if (function == null) continue;
      functions.add((path: path, at: match.start));
      final key = RegExp(r'\s*String\s+(\w+)\s*[,)]')
          .matchAsPrefix(text, function.end);
      if (key != null) {
        wrappers.add((
          path: path,
          name: function[1]!,
          parameter: key[1]!,
          at: match.start,
        ));
      }
    }
  }

  void take(String path, String text, int from, {String? wrapperParameter}) {
    final argument = RegExp(r'''\s*('[^'$]*'|"[^"$]*"|[^,()]+)''')
        .matchAsPrefix(text, from)?[1]
        ?.trim();
    if (argument == null) {
      unreadable.add('$path: ?');
    } else if (argument.startsWith("'") || argument.startsWith('"')) {
      keys[argument.substring(1, argument.length - 1)] = path;
    } else if (argument != wrapperParameter &&
        // The key of another setting, which is scanned where it is declared.
        !RegExp(r'^\w+\.key$').hasMatch(argument)) {
      unreadable.add('$path: $argument');
    }
  }

  for (final MapEntry(key: path, value: text) in code.entries) {
    // The class itself: its constructor names no key.
    if (path.endsWith('platform/domain/setting.dart')) continue;
    for (final match in RegExp(r'\bSetting\b').allMatches(text)) {
      final i = _skipGenerics(text, match.end);
      // A torn-off constructor hides its key from this scan.
      if (text.startsWith('.new', i)) {
        unreadable.add('$path: Setting.new');
        continue;
      }
      if (i >= text.length || text[i] != '(') continue;
      // A parameter is a safe key only inside the wrapper that takes it: the
      // nearest function above must be that wrapper.
      final nearest = functions
          .where((f) => f.path == path && f.at < match.start)
          .lastOrNull;
      final around = wrappers
          .where((w) => w.path == path && w.at == nearest?.at)
          .firstOrNull;
      take(path, text, i + 1, wrapperParameter: around?.parameter);
    }
  }
  for (final wrapper in wrappers) {
    for (final MapEntry(key: path, value: text) in code.entries) {
      if (wrapper.name.startsWith('_') && path != wrapper.path) continue;
      // Also a static one called through its class.
      final call = RegExp(
        '(?<![\\w.])(?:_?[A-Z]\\w*\\.)?${wrapper.name}\\s*(?:<[^()]*>)?\\(',
      );
      for (final match in call.allMatches(text)) {
        // Its own declaration.
        if (RegExp(r'\s*String\s+\w').matchAsPrefix(text, match.end) != null) {
          continue;
        }
        take(path, text, match.end);
      }
    }
  }

  // Keys that go straight to the store.
  final constants = {
    for (final text in code.values)
      // Top level only: a constant inside a function says nothing about a name
      // used elsewhere.
      for (final m in RegExp(
        '${undoBreak == 17 ? '' : '^'}'
        r"const\s+(\w+)\s*=\s*'([^'$]*)'",
        multiLine: true,
      ).allMatches(text))
        m[1]!: m[2]!,
  };
  final direct = RegExp(
    r'(?:\b\w*(?:[sS]tore|[sS]ettings)|settingsStoreProvider\))'
    r'\s*[?!]?\.\s*(?:read|write)\(\s*([^,()]+)',
  );
  for (final MapEntry(key: path, value: text) in code.entries) {
    if (!text.contains('SettingsStore') &&
        !text.contains('settingsStoreProvider')) {
      continue;
    }
    for (final match in direct.allMatches(text)) {
      final argument = match[1]!.trim();
      if (RegExp(r'^\w+\.key$').hasMatch(argument)) continue;
      if (constants[argument] case final key?) {
        keys[key] = path;
      } else {
        unreadable.add('$path: $argument');
      }
    }
  }
  return (keys: keys, unreadable: unreadable);
}

/// The index after the `<…>` that starts at [from], if any.
int _skipGenerics(String text, int from) {
  var i = from;
  if (i < text.length && text[i] == '<') {
    var depth = 0;
    do {
      if (text[i] == '<') depth++;
      if (text[i] == '>') depth--;
      i++;
    } while (depth > 0 && i < text.length);
  }
  return i;
}

/// What the scanned [keys] and the two lists disagree on.
List<String> settingGaps(
  Map<String, String> keys, {
  required Set<String> exported,
  required Map<String, List<String>> omitted,
}) {
  final left = [for (final list in omitted.values) ...list];
  bool covers(String entry, String key) => entry.endsWith('*')
      ? key.startsWith(entry.substring(0, entry.length - 1))
      : key == entry;
  return [
    for (final MapEntry(key: key, value: path) in keys.entries)
      if ((exported.contains(key) ? 1 : 0) +
              left.where((e) => covers(e, key)).length !=
          1)
        'setting $key (declared in $path) must be listed once. $_settingsHelp',
    for (final entry in [...exported, ...left])
      if (!entry.endsWith('*') && !keys.containsKey(entry))
        'setting $entry is listed but no code declares it. $_settingsHelp',
  ];
}
