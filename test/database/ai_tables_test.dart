import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/schema_guard.dart';

import 'support/test_db.dart';

Future<int> _conversation(AppDatabase db, {String title = 'Chat'}) async {
  await db.customStatement(
    'INSERT INTO ai_conversations '
    '(title, permission, created_at, updated_at, last_message_at) '
    "VALUES (?, 'ask', 1, 1, 1)",
    [title],
  );
  final rows = await db.customSelect('SELECT last_insert_rowid() AS id').get();
  return rows.single.read<int>('id');
}

Future<void> _message(AppDatabase db, int conversationId, int seq) {
  return db.customStatement(
    'INSERT INTO ai_messages '
    '(conversation_id, seq, role, parts_json, state, created_at) '
    "VALUES (?, ?, 'user', '[]', 'complete', 1)",
    [conversationId, seq],
  );
}

Future<int> _messageCount(AppDatabase db) async {
  final rows = await db
      .customSelect('SELECT COUNT(*) AS n FROM ai_messages')
      .get();
  return rows.single.read<int>('n');
}

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  test('deleting a conversation cascades its messages', () async {
    final a = await _conversation(db);
    final b = await _conversation(db, title: 'Other');
    await _message(db, a, 0);
    await _message(db, a, 1);
    await _message(db, b, 0);

    await db.customStatement('DELETE FROM ai_conversations WHERE id = ?', [a]);

    expect(await _messageCount(db), 1);
  });

  test('seq is unique per conversation', () async {
    final a = await _conversation(db);
    await _message(db, a, 0);
    await expectLater(_message(db, a, 0), throwsConstraint('UNIQUE'));
  });

  test('messages of two conversations may share seq', () async {
    final a = await _conversation(db);
    final b = await _conversation(db, title: 'Other');
    await _message(db, a, 0);
    await _message(db, b, 0);
    expect(await _messageCount(db), 2);
  });

  test('a message needs an existing conversation', () async {
    await expectLater(_message(db, 999, 0), throwsConstraint('FOREIGN KEY'));
  });

  test('a skill is shown in the slash list unless told otherwise, and its '
      'id is never used again', () async {
    Future<int> insert() => db.customInsert(
      'INSERT INTO ai_skills '
      '(name, description, instructions, created_at, updated_at) '
      "VALUES ('a', '', 'b', 1, 1)",
    );
    final first = await insert();
    final row = await db.customSelect('SELECT * FROM ai_skills').getSingle();
    expect(row.data['show_in_slash'], 1);
    expect(row.data['tools_json'], isNull);
    await db.customStatement('DELETE FROM ai_skills');
    expect(await insert(), greaterThan(first));
  });

  test('an installed skill is read back, shown in the slash list unless told '
      'otherwise, one row per install id', () async {
    Future<void> insert() => db.customStatement(
      'INSERT INTO ai_store_skills '
      '(install_id, skill_id, repo_url, version, sha256, size, name, author, '
      'description, instructions, tools_json, installed_at, updated_at) '
      "VALUES ('skill-1', 'mix', 'https://example.com/c.json', 2, 'ab', 3, "
      "'Mix', 'An', 'Makes a mix', 'Do it', '[]', 4, 5)",
    );
    await insert();
    final row = await db.select(db.aiStoreSkills).getSingle();
    expect(row.installId, 'skill-1');
    expect(row.skillId, 'mix');
    expect(row.repoUrl, 'https://example.com/c.json');
    expect(row.version, 2);
    expect(row.sha256, 'ab');
    expect(row.size, 3);
    expect(row.name, 'Mix');
    expect(row.author, 'An');
    expect(row.description, 'Makes a mix');
    expect(row.instructions, 'Do it');
    expect(row.toolsJson, '[]');
    expect(row.showInSlash, isTrue);
    expect(row.installedAt, 4);
    expect(row.updatedAt, 5);
    await expectLater(insert(), throwsConstraint('UNIQUE'));
  });

  test('fresh database passes the schema guard', () async {
    final dir = await Directory.systemTemp.createTemp('hilody-ai-tables');
    addTearDown(() => dir.delete(recursive: true));
    final file = AppDatabase(NativeDatabase(File('${dir.path}/hilody.db')));
    addTearDown(file.close);
    await file.openedConnection();

    await verifyDevSchema(
      file,
      openReference: () => AppDatabase(NativeDatabase.memory()),
    );
  });
}
