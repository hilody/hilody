import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/skill_validation.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/database/state/database_providers.dart';

import '../../database/support/test_db.dart';

SkillDraft draft(
  String name, {
  String description = '',
  String instructions = 'Do it.',
}) => (
  name: name,
  description: description,
  instructions: instructions,
  tools: null,
);

void main() {
  late ProviderContainer container;
  late SkillOps ops;

  setUp(() {
    final db = openTestDb();
    addTearDown(db.close);
    container = ProviderContainer.test(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    ops = container.read(skillOpsProvider);
  });

  Future<List<String>> names() async => [
    for (final s in await container.read(aiSkillsProvider.future)) s.name,
  ];

  Future<String> add(String name) async =>
      (await ops.create(draft(name)) as SkillWritten).id;

  Future<int> at(String id) async =>
      (await container.read(aiSkillStoreProvider).byId(id))!.updatedAt;

  test('the list is sorted by folded name and follows every change', () async {
    container.listen(aiSkillsProvider, (_, _) {});
    expect(await names(), isEmpty);
    final zebra = await add('zebra');
    await add('Đường');
    await add('echo');
    await pumpEventQueue();
    expect(await names(), ['Đường', 'echo', 'zebra']);

    await ops.edit(zebra, draft('an'), expectedUpdatedAt: await at(zebra));
    await pumpEventQueue();
    expect(await names(), ['an', 'Đường', 'echo']);

    await ops.toggleSlash(zebra, show: false);
    await pumpEventQueue();
    final list = await container.read(aiSkillsProvider.future);
    expect(list.first.showInSlash, isFalse);

    await ops.delete(zebra, expectedUpdatedAt: list.first.updatedAt);
    await pumpEventQueue();
    expect(await names(), ['Đường', 'echo']);
  });

  test('text is cleaned before it is judged and stored', () async {
    final written = await ops.create(
      draft(
        ' Ly\u{E0041}rics\u200B ',
        description: ' d\u{E0041} ',
        instructions: 'one\r\ntwo\u{E0041}',
      ),
    );
    final skill = await container
        .read(aiSkillStoreProvider)
        .byId((written as SkillWritten).id);
    expect(skill!.name, 'Lyrics');
    expect(skill.description, 'd');
    expect(skill.instructions, 'one\ntwo');
    // Forty visible characters and a hidden one are not too long.
    expect(
      await ops.create(draft('${'n' * 40}\u{E0041}')),
      isA<SkillWritten>(),
    );
    expect(await ops.create(draft('lyrics\u200B')), isA<SkillNameTaken>());
  });

  test('a form can tell the failures apart', () async {
    final id = await add('a');
    await add('b');
    final invalid = await ops.create(draft('a', instructions: '{{input}}'));
    expect((invalid as SkillInvalid).issues.map((i) => i.kind), [
      SkillIssueKind.duplicateName,
      SkillIssueKind.inputVariable,
    ]);
    final when = await at(id);
    expect(
      await ops.edit(id, draft('B'), expectedUpdatedAt: when),
      isA<SkillNameTaken>(),
    );
    expect(
      await ops.edit(id, draft('a'), expectedUpdatedAt: when - 1),
      isA<SkillStale>(),
    );
    expect(
      await ops.edit(id, draft(''), expectedUpdatedAt: when),
      isA<SkillInvalid>(),
    );
    await ops.delete(id, expectedUpdatedAt: when);
    expect(
      await ops.edit(id, draft('a'), expectedUpdatedAt: when),
      isA<SkillStale>(),
    );
    expect(await ops.duplicate(id, suffix: ' (copy)'), isA<SkillStale>());
  });

  test('duplicating twice gives two names and keeps the rest', () async {
    final id = await add('a');
    await ops.toggleSlash(id, show: false);
    await ops.duplicate(id, suffix: ' (copy)');
    await ops.duplicate(id, suffix: ' (copy)');
    expect(await names(), ['a', 'a (copy)', 'a (copy) (2)']);
    final list = await container.read(aiSkillsProvider.future);
    expect(list.map((s) => s.showInSlash), everyElement(isFalse));
    expect(list.map((s) => s.instructions), everyElement('Do it.'));
  });
}
