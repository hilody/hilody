import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/undo_break.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/backup/domain/backup_columns.dart';
import 'package:hilody/src/backup/domain/backup_settings.dart';
import 'package:hilody/src/online/data/tracks/card_refs.dart';

import '../database/support/test_db.dart';
import 'support/coverage.dart';

/// Every Dart file of the app and its packages that is written by hand.
Map<String, String> _appSources() => {
  for (final root in [
    Directory('lib'),
    for (final package in Directory('packages').listSync())
      Directory('${package.path}/lib'),
  ])
    if (root.existsSync())
      for (final file in root.listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') &&
            !file.path.endsWith('.drift.dart') &&
            !file.path.endsWith('.g.dart') &&
            !file.path.startsWith('lib/src/rust/') &&
            !file.path.startsWith('lib/l10n/'))
          file.path: file.readAsStringSync(),
};

void main() {
  // The tests once per break, so that no break hides another: group `break 0`
  // is the control and must stay green.
  for (final number in const [0, 17]) {
    group('break $number:', () {
      setUp(() => undoBreak = number);
      tearDown(() => undoBreak = 0);
      _tests();
    });
  }
}

void _tests() {
  test('every table and column is declared', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final schema = {
      for (final table in db.allTables)
        table.actualTableName: {for (final c in table.$columns) c.$name},
    };
    // The tables of the `.drift` files are among them.
    expect(schema.keys, containsAll(['play_stats_ctl', 'track_search']));
    expect(columnGaps(schema), isEmpty);

    expect(
      columnGaps({
        ...schema,
        'tracks': {...schema['tracks']!, 'mood'},
        'moods': {'id'},
      }),
      [
        allOf(contains('tracks.mood'), contains('backup_columns.dart')),
        allOf(contains('table moods'), contains('backup_columns.dart')),
      ],
    );
  });

  test('every key of extra_tags is declared', () {
    // The keys written by name in the codec, and those of the card ids.
    final codec = File('lib/src/library/domain/tags/extra_tags.dart')
        .readAsStringSync();
    final ids = jsonDecode(
      encodeCardRefs(
        null,
        const CardRefs(
          album: RefEntry(id: 'a', name: 'A'),
        ),
      )!,
    ) as Map<String, Object?>;
    final written = {
      for (final m in RegExp(r"'(\w+)':|map\['(\w+)'\]").allMatches(codec))
        (m[1] ?? m[2])!,
      ...ids.keys,
    };
    expect(
      written,
      unorderedEquals([
        ...backupExtraTagKeys,
        for (final keys in backupOmittedExtraTagKeys.values) ...keys,
      ]),
      reason:
          'Open lib/src/backup/domain/backup_columns.dart and name each key of '
          'track_details.extra_tags as exported or omitted with the reason.',
    );
  });

  test('every setting is declared', () {
    final sources = _appSources();
    final scan = scanSettingKeys(sources);
    // A key built at run time, which `ai.tools.*` covers, and the loop of the
    // backup writer, which walks declared keys only.
    expect(
      scan.unreadable,
      unorderedEquals([
        'lib/src/ai/data/ai_settings_store.dart: g.fullKey',
        'lib/src/backup/data/backup_reader.dart: key',
      ]),
    );
    expect(
      AiToolGroup.values.map((g) => g.fullKey),
      everyElement(startsWith('ai.tools.')),
    );
    // Both ways of declaring through a helper, and a key without a `Setting`.
    expect(
      scan.keys.keys,
      containsAll([
        'appearance.bubble_turn',
        'lyrics.reading.size',
        'plugins.webSession',
        'library.cloud_login_waiting',
      ]),
    );
    expect(
      settingGaps(
        scan.keys,
        exported: backupExportedSettings,
        omitted: backupOmittedSettings,
      ),
      isEmpty,
    );

    final added = scanSettingKeys({
      ...sources,
      'lib/src/shell/state/fake.dart': '''
Setting<bool> _toggle(String key) => Setting<bool>(key, false);
final fakeSetting = _toggle('fake.toggle');
final otherSetting = Setting<Map<String, int>>('fake.plain', const {});
''',
    });
    expect(
      settingGaps(
        added.keys,
        exported: backupExportedSettings,
        omitted: backupOmittedSettings,
      ),
      unorderedEquals([
        allOf(contains('fake.toggle'), contains('backup_settings.dart')),
        allOf(contains('fake.plain'), contains('fake.dart')),
      ]),
    );

    // Shapes of helper the scan must see through, or else report.
    final shapes = scanSettingKeys({
      'a.dart': '''
class Keys {
  static Setting<bool> toggle(String key) => Setting<bool>(key, false);
}
final a = Keys.toggle('fake.static');
''',
      'b.dart': '''
Setting<bool> _first(String key) => Setting<bool>(key, false);
Setting<bool> _second(bool initial, String key) => Setting<bool>(key, initial);
''',
      'c.dart': '''
Setting<bool> _first(String key) => Setting<bool>(key, false);
Setting<bool> _named({required String key}) => Setting<bool>(key, false);
''',
      'd.dart': '''
final make = Setting<bool>.new;
''',
    });
    expect(shapes.keys.keys, ['fake.static']);
    expect(shapes.unreadable, [
      'b.dart: key',
      'c.dart: key',
      'd.dart: Setting.new',
    ]);
  });
}
