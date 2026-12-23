import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/database/state/database_providers.dart';

import '../../database/support/test_db.dart';

void main() {
  test('the summary counts the skills and the ones to fix', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final container = ProviderContainer.test(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    container.listen(aiSkillsSummaryProvider, (_, _) {});
    expect(container.read(aiSkillsSummaryProvider), isNull);
    await container.read(aiSkillsProvider.future);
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
    expect(container.read(aiSkillsSummaryProvider), (count: 5, toFix: 3));
  });
}
