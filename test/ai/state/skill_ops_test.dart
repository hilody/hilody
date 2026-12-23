import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/skills/skill_validation.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/database/state/database_providers.dart';

import '../../database/support/test_db.dart';

SkillDraft draft(
  String name, {
  String description = '',
  String instructions = 'Do it.',
  List<String>? tools,
}) => (
  name: name,
  description: description,
  instructions: instructions,
  tools: tools,
);

void main() {
  late ProviderContainer container;
  late SkillOps ops;
  late AppDatabase db;

  setUp(() {
    db = openTestDb();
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

  test('the list has a skill as soon as its write ends', () async {
    container.listen(aiSkillsProvider, (_, _) {});
    expect(await names(), isEmpty);
    await add('a');
    expect(await names(), ['a']);
  });

  test('names that fold alike keep their order in a long list', () async {
    for (var i = 10; i < 25; i++) {
      for (final word in ['Lỗi', 'Lời', 'Lối']) {
        await add('$word $i');
      }
    }
    expect(await names(), [
      for (var i = 10; i < 25; i++) ...(['Lỗi $i', 'Lời $i', 'Lối $i']..sort()),
    ]);
  });

  test('disposing the providers closes the store', () async {
    final done = container.read(aiSkillStoreProvider).changes.drain<void>();
    container.dispose();
    await done;
  });

  test('create, edit and duplicate keep the tools and description', () async {
    final store = container.read(aiSkillStoreProvider);
    Future<AiSkill?> written(Future<SkillWrite> write) async =>
        store.byId((await write as SkillWritten).id);

    for (final (i, (first, second)) in [
      (<String>['x'], <String>[]),
      (<String>[], ['x', 'y']),
      (null, ['x']),
    ].indexed) {
      final made = (await written(
        ops.create(draft('s$i', description: 'one', tools: first)),
      ))!;
      expect(made.tools, first);
      expect(made.description, 'one');
      final edited = (await written(
        ops.edit(
          made.id,
          draft('s$i', description: 'two', tools: second),
          expectedUpdatedAt: made.updatedAt,
        ),
      ))!;
      expect(edited.tools, second);
      expect(edited.description, 'two');
      final copy = (await written(ops.duplicate(made.id, suffix: ' (copy)')))!;
      expect(copy.tools, second);
      expect(copy.description, 'two');
    }
  });

  test('a copy of a skill with a damaged tool list has no tools', () async {
    final id = await add('a');
    await db.customStatement("UPDATE ai_skills SET tools_json = '{'");
    await ops.duplicate(id, suffix: ' (copy)');
    final list = await container.read(aiSkillsProvider.future);
    expect(list.map((s) => s.tools), everyElement(isEmpty));
  });

  test('a bad tool name and a long description are refused', () async {
    Future<List<SkillIssueKind>> kinds(SkillDraft d) async => [
      for (final i in (await ops.create(d) as SkillInvalid).issues) i.kind,
    ];
    expect(await kinds(draft('a', tools: ['no spaces'])), hasLength(1));
    expect(
      await kinds(
        draft('a', description: 'd' * (skillDescriptionMaxChars + 1)),
      ),
      hasLength(1),
    );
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
    // Its own name is not taken.
    final own = await ops.edit(
      id,
      draft('a', instructions: '{{input}}'),
      expectedUpdatedAt: when,
    );
    expect((own as SkillInvalid).issues.map((i) => i.kind), [
      SkillIssueKind.inputVariable,
    ]);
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
