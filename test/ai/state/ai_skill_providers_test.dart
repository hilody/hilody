import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/ai/state/store_skill_providers.dart';
import 'package:hilody/src/database/state/database_providers.dart';

import '../../database/support/test_db.dart';

void main() {
  test('the chat lists both kinds by name, or an error', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final container = ProviderContainer.test(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    final store = container.read(aiSkillStoreProvider);
    for (final name in ['Lối', 'Anh']) {
      await store.insert((
        name: name,
        description: '',
        instructions: 'x',
        tools: null,
      ));
    }
    await db.customStatement(
      'INSERT INTO ai_store_skills (install_id, skill_id, repo_url, version, '
      'sha256, size, name, author, description, instructions, tools_json, '
      "installed_at, updated_at) VALUES ('skill-a', 'a', 'r', 1, 'h', 1, "
      "'Em', '', 'd', 'x', '[]', 0, 0)",
    );
    container.listen(chatSkillsProvider, (_, _) {});
    final skills = await container.read(chatSkillsProvider.future);
    expect([for (final s in skills) s.name], ['Anh', 'Em', 'Lối']);

    await db.customStatement('ALTER TABLE ai_store_skills RENAME TO gone');
    container.invalidate(storeSkillsProvider);
    await expectLater(
      container.read(chatSkillsProvider.future),
      throwsA(anything),
    );
    expect(container.read(chatSkillsProvider).hasError, isTrue);
  });

  test('the summary counts the skills and the ones to fix', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final container = ProviderContainer.test(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    container.listen(aiSkillsSummaryProvider, (_, _) {});
    expect(container.read(aiSkillsSummaryProvider), isNull);
    await container.read(aiSkillsProvider.future);
    await container.read(storeSkillsProvider.future);
    expect(container.read(aiSkillsSummaryProvider), (count: 0, toFix: 0));

    // Written to the store as given: the ops would refuse these.
    final store = container.read(aiSkillStoreProvider);
    for (final (name, instructions) in [
      ('fine', '{{queue}}'),
      ('unknown', '{{weather}}'),
      ('input', '{{input}}'),
      ('damaged', 'Do it.'),
      // Not a problem the card counts.
      ('empty', ''),
    ]) {
      await store.insert((
        name: name,
        description: '',
        instructions: instructions,
        tools: null,
      ));
    }
    await db.customStatement(
      "UPDATE ai_skills SET tools_json = '{' WHERE name = 'damaged'",
    );
    container.invalidate(aiSkillsProvider);
    await container.read(aiSkillsProvider.future);
    await container.read(storeSkillsProvider.future);
    expect(container.read(aiSkillsSummaryProvider), (count: 5, toFix: 3));

    // An installed skill counts, and never as one to fix.
    await db.customStatement(
      'INSERT INTO ai_store_skills (install_id, skill_id, repo_url, version, '
      'sha256, size, name, author, description, instructions, tools_json, '
      "installed_at, updated_at) VALUES ('skill-a', 'a', 'r', 1, 'h', 1, "
      "'a', '', 'd', '{{weather}}', '{', 0, 0)",
    );
    container.invalidate(storeSkillsProvider);
    await container.read(storeSkillsProvider.future);
    expect(container.read(aiSkillsSummaryProvider), (count: 6, toFix: 3));
  });
}
