import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/skill_store.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:logging/logging.dart';

SkillDraft draft(
  String name, {
  String instructions = 'Do it.',
  List<String>? tools,
}) => (name: name, description: '', instructions: instructions, tools: tools);

void main() {
  late Directory dir;
  late AppDatabase db;
  late SkillStore store;
  var now = 100;

  /// A second connection to the same file.
  Future<SkillStore> other() async {
    final second = AppDatabase.file(File('${dir.path}/hilody.db'));
    addTearDown(second.close);
    await second.openedConnection();
    final s = SkillStore(second, clock: () => now);
    addTearDown(s.dispose);
    return s;
  }

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('hilody_skills_');
    db = AppDatabase.file(File('${dir.path}/hilody.db'));
    await db.openedConnection();
    now = 100;
    store = SkillStore(db, clock: () => now);
  });
  tearDown(() async {
    store.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<String> add(String name, {List<String>? tools}) async =>
      (await store.insert(draft(name, tools: tools)) as SkillWritten).id;

  test('keeps every, none and named tools apart', () async {
    final every = await add('a');
    final none = await add('b', tools: []);
    final named = await add('c', tools: ['x', 'y']);
    expect((await store.byId(every))!.tools, isNull);
    expect((await store.byId(none))!.tools, isEmpty);
    expect((await store.byId(named))!.tools, ['x', 'y']);
    expect(await store.all(), hasLength(3));
    expect(await store.byId('nope'), isNull);
  });

  test('two creates with one name: one wins', () async {
    final second = await other();
    final results = await Future.wait([
      store.insert(draft('Lời bài hát')),
      second.insert(draft('LỜI BÀI HÁT')),
    ]);
    expect(results.whereType<SkillWritten>(), hasLength(1));
    expect(results.whereType<SkillNameTaken>(), hasLength(1));
    expect(await store.all(), hasLength(1));
  });

  test('two edits from one version: the second is refused', () async {
    final id = await add('a');
    final second = await other();
    final results = await Future.wait([
      store.update(
        id,
        draft('a', instructions: 'first'),
        expectedUpdatedAt: 100,
      ),
      second.update(
        id,
        draft('a', instructions: 'second'),
        expectedUpdatedAt: 100,
      ),
    ]);
    expect(results.whereType<SkillWritten>(), hasLength(1));
    expect(results.whereType<SkillStale>(), hasLength(1));
    final kept = results.first is SkillWritten ? 'first' : 'second';
    expect((await store.byId(id))!.instructions, kept);
  });

  test('two renames to one name: one wins', () async {
    final a = await add('a');
    final b = await add('b');
    final second = await other();
    final results = await Future.wait([
      store.update(a, draft('Same'), expectedUpdatedAt: 100),
      second.update(b, draft('SAME'), expectedUpdatedAt: 100),
    ]);
    expect(results.whereType<SkillWritten>(), hasLength(1));
    expect(results.whereType<SkillNameTaken>(), hasLength(1));
  });

  test('a copy name taken in another case is skipped', () async {
    await add('a');
    await add('A (COPY)');
    await store.insert(draft('A'), copySuffix: ' (copy)');
    expect((await store.all()).last.name, 'A (copy) (2)');
  });

  test('a write that ends after dispose does not throw', () async {
    final pending = store.insert(draft('a'));
    store.dispose();
    expect(await pending, isA<SkillWritten>());
  });

  test('updated_at grows though the clock does not', () async {
    final id = await add('a');
    now = 50;
    await store.update(id, draft('a'), expectedUpdatedAt: 100);
    expect((await store.byId(id))!.updatedAt, 101);
    expect((await store.byId(id))!.createdAt, 100);
  });

  test('a rename to a taken name is refused, its own name is not', () async {
    await add('Lời');
    final id = await add('Lối');
    expect(
      await store.update(id, draft('lời'), expectedUpdatedAt: 100),
      isA<SkillNameTaken>(),
    );
    expect((await store.byId(id))!.name, 'Lối');
    expect(
      await store.update(id, draft('LỐI'), expectedUpdatedAt: 100),
      isA<SkillWritten>(),
    );
  });

  test('edit and delete after a delete or a change are stale', () async {
    final id = await add('a');
    expect(await store.delete(id, expectedUpdatedAt: 99), isA<SkillStale>());
    expect(await store.byId(id), isNotNull);
    expect(await store.delete(id, expectedUpdatedAt: 100), isA<SkillWritten>());
    expect(
      await store.update(id, draft('a'), expectedUpdatedAt: 100),
      isA<SkillStale>(),
    );
    expect(await store.delete(id, expectedUpdatedAt: 100), isA<SkillStale>());
    expect(await store.all(), isEmpty);
  });

  test('the slash switch leaves updated_at', () async {
    final id = await add('a');
    now = 200;
    expect(await store.setShowInSlash(id, false), isTrue);
    final skill = (await store.byId(id))!;
    expect(skill.showInSlash, isFalse);
    expect(skill.updatedAt, 100);
    expect(await store.setShowInSlash('999', false), isFalse);
  });

  test('copies of a 40 character name fit and differ', () async {
    final long = 'n' * 40;
    await add(long);
    for (var i = 0; i < 2; i++) {
      await store.insert(draft(long), copySuffix: ' (copy)');
    }
    expect(
      [for (final s in await store.all()) s.name],
      [long, '${'n' * 33} (copy)', '${'n' * 29} (copy) (2)'],
    );
  });

  test('each stored change is reported, a refused one is not', () async {
    var events = 0;
    final sub = store.changes.listen((_) => events++);
    addTearDown(sub.cancel);
    final id = await add('a');
    await store.insert(draft('a'));
    await store.update(id, draft('a'), expectedUpdatedAt: 1);
    await store.delete(id, expectedUpdatedAt: 1);
    await store.setShowInSlash(id, false);
    await store.update(id, draft('b'), expectedUpdatedAt: 100);
    await store.delete(id, expectedUpdatedAt: 101);
    await pumpEventQueue();
    expect(events, 4);
  });

  for (final json in ['{', '"x"', '{"a":1}', '[1]', '["a",null]', '', 'null']) {
    test('a damaged tool list $json reads as no tools, with one log line '
        'and no skill text', () async {
      final id = await add('secret name');
      await db.customStatement('UPDATE ai_skills SET tools_json = ?', [json]);
      final lines = <String>[];
      final sub = Logger.root.onRecord.listen((r) => lines.add(r.message));
      addTearDown(sub.cancel);

      final skill = (await store.byId(id))!;

      expect(skill.tools, isEmpty);
      expect(skill.toolsDamaged, isTrue);
      expect(lines, hasLength(1));
      expect(lines.single, isNot(contains('secret')));
    });
  }
}
