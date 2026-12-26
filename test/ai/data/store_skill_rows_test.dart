import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/store_skill_rows.dart';
import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/plugins/domain/skills/catalog_skill_entry.dart';

import '../../database/support/test_db.dart';

StoreSkillPack _pack(int version) => StoreSkillPack(
  entry: CatalogSkillEntry(
    id: 'run',
    version: version,
    name: 'Running',
    description: 'd',
    tools: const [],
    path: Uri.parse('https://a/SKILL.md'),
    size: 1,
    sha256: 'h$version',
  ),
  repoUrl: 'https://a/x.json',
  name: 'Running',
  description: 'd',
  instructions: 'v$version',
  tools: const ['search_library'],
);

void main() {
  final id = storeSkillInstallId('https://a/x.json', 'run');

  test(
    'an update needs the version it replaces and keeps the switch',
    () async {
      final db = openTestDb();
      addTearDown(db.close);
      final rows = StoreSkillRows(db);
      var changes = 0;
      rows.changes.listen((_) => changes++);

      expect(await rows.insert(_pack(1)), isTrue);
      expect(await rows.insert(_pack(2)), isFalse);
      expect((await rows.byId(id))!.version, 1);
      expect(await rows.setShowInSlash(id, false), isTrue);

      expect(await rows.update(_pack(3), fromVersion: 2), isFalse);
      expect((await rows.byId(id))!.skill.instructions, 'v1');
      expect(await rows.update(_pack(3), fromVersion: 1), isTrue);
      final updated = (await rows.byId(id))!;
      expect(updated.version, 3);
      expect(updated.sha256, 'h3');
      expect(updated.skill.instructions, 'v3');
      expect(updated.skill.showInSlash, isFalse);

      expect(await rows.delete(id), isTrue);
      expect(await rows.update(_pack(4), fromVersion: 3), isFalse);
      expect(await rows.all(), isEmpty);
      // Insert, switch, update, delete.
      expect(changes, 4);
    },
  );

  test('a tool list that cannot be read is no tool', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final rows = StoreSkillRows(db);
    await rows.insert(_pack(1));
    for (final stored in ['{', 'null']) {
      await db.customStatement('UPDATE ai_store_skills SET tools_json = ?', [
        stored,
      ]);
      expect((await rows.all()).single.skill.tools, <String>[], reason: stored);
    }
  });
}
