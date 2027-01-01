import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' show QueryExecutor, QueryInterceptor;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/conversation/ai_conversation.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/parts_codec.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/state/ai_chat_stats_provider.dart';
import 'package:hilody/src/ai/state/ai_conversation_store_provider.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';

import 'conversation_store_fixtures.dart';

class _Selects extends QueryInterceptor {
  final sql = <String>[];

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    sql.add(statement);
    return executor.runSelect(statement, args);
  }
}

void main() {
  late AppDatabase db;
  late ConversationStore store;

  setUp(() {
    db = openDb();
    store = ConversationStore(db);
  });
  tearDown(() async {
    store.dispose();
    await db.close();
  });

  test('append assigns increasing seq under concurrent appends', () async {
    final chat = await newChat(store);
    final made = await Future.wait([
      for (var i = 0; i < 20; i++) addUser(store, chat.id, 'm$i'),
    ]);
    expect(made.toSet(), hasLength(20));
    final seqs = [
      for (final m in await store.messages(chat.id, limit: 100)) m.message.seq,
    ];
    expect(seqs, [for (var i = 1; i <= 20; i++) i]);
  });

  test('append over the row cap writes nothing and throws', () async {
    final chat = await newChat(store);
    await expectLater(
      store.append(
        NewAiMessage(
          conversationId: chat.id,
          role: AiMessageRole.user,
          parts: [TextPart('x' * (1024 * 1024 + 1))],
        ),
      ),
      throwsA(isA<AiStoreTooLarge>()),
    );
    expect(await store.messages(chat.id), isEmpty);
  });

  test('list orders by last message and rename stops auto titles', () async {
    var now = 1000;
    store = ConversationStore(db, clock: () => now++);
    final a = await newChat(store, title: 'A');
    final b = await newChat(store, title: 'B');
    await addUser(store, b.id);
    await addUser(store, a.id);
    expect([for (final c in await store.list()) c.title], ['A', 'B']);
    expect(await store.setAutoTitle(b.id, 'Generated'), isTrue);
    await store.rename(b.id, 'Mine');
    expect(await store.setAutoTitle(b.id, 'Again'), isFalse);
    final got = (await store.conversation(b.id))!;
    expect(got.title, 'Mine');
    expect(got.titleAuto, isFalse);
  });

  test('list and search leave out conversations with no message', () async {
    final empty = await newChat(store, title: 'Needle empty');
    final used = await newChat(store, title: 'Needle used');
    await addUser(store, used.id);
    expect([for (final c in await store.list()) c.id], [used.id]);
    expect([for (final c in await store.list(limit: 5)) c.id], [used.id]);
    expect([for (final c in await store.search('needle')) c.id], [used.id]);
    expect((await store.latestEmpty())?.id, empty.id);
  });

  test('latestEmpty is the newest chat without messages', () async {
    expect(await store.latestEmpty(), isNull);
    final a = await newChat(store);
    final b = await newChat(store);
    expect((await store.latestEmpty())!.id, b.id);
    await addUser(store, b.id);
    expect((await store.latestEmpty())!.id, a.id);
    await addUser(store, a.id);
    expect(await store.latestEmpty(), isNull);
  });

  test('deleteAll removes conversations and messages', () async {
    final a = await newChat(store);
    final b = await newChat(store);
    await addUser(store, a.id);
    await addUser(store, b.id);
    await store.deleteAll();
    expect(await store.list(), isEmpty);
    expect(await db.select(db.aiMessages).get(), isEmpty);
  });

  test('delete removes one conversation and its messages only', () async {
    final a = await newChat(store);
    final b = await newChat(store);
    await addUser(store, a.id);
    await addUser(store, b.id);
    await store.delete(a.id);
    expect([for (final c in await store.list()) c.id], [b.id]);
    expect(await db.select(db.aiMessages).get(), hasLength(1));
  });

  test('latestUserSkill reads the latest user message only', () async {
    SkillPart skill(String id) =>
        SkillPart(source: SkillSource.user, id: id, name: 'S$id', tools: null);
    Future<int> add(AiMessageRole role, List<AiPart> parts, int chat) async =>
        (await store.append(
          NewAiMessage(conversationId: chat, role: role, parts: parts),
        )).message.seq;

    final chat = await newChat(store);
    final other = await newChat(store);
    expect(await store.latestUserSkill(chat.id), isNull);
    await add(AiMessageRole.user, [skill('1')], chat.id);
    final second = await add(AiMessageRole.user, [skill('2')], chat.id);
    for (var i = 0; i < 60; i++) {
      await add(AiMessageRole.assistant, [const TextPart('r')], chat.id);
    }
    // Higher seq values than any message of the chat being read.
    for (var i = 0; i < 70; i++) {
      await add(AiMessageRole.user, [skill('9')], other.id);
    }
    expect((await store.latestUserSkill(chat.id))!.id, '2');
    expect((await store.latestUserSkill(chat.id, beforeSeq: second))!.id, '1');
    await add(AiMessageRole.user, [const TextPart('plain')], chat.id);
    expect(await store.latestUserSkill(chat.id), isNull);
  });

  test('search matches title and text', () async {
    final a = await newChat(store, title: 'Nhạc buồn');
    final b = await newChat(store, title: 'Other');
    final c = await newChat(store, title: 'Third');
    await addUser(store, a.id, 'hi');
    await addUser(store, b.id, 'Tìm bài về MÙA ĐÔNG');
    await store.append(
      NewAiMessage(
        conversationId: c.id,
        role: AiMessageRole.assistant,
        state: AiMessageState.streaming,
        liveText: 'Winter is coming',
      ),
    );
    Set<int> ids(List<AiConversation> l) => {for (final x in l) x.id};
    expect(ids(await store.search('buồn')), {a.id});
    expect(ids(await store.search('mùa đông')), {b.id});
    expect(ids(await store.search('WINTER')), {c.id});
    expect(await store.search('absent'), isEmpty);
    expect(await store.search('  '), isEmpty);
  });

  test('search reads the names and values drawn among the words', () async {
    final a = await newChat(store);
    await store.append(
      NewAiMessage(
        conversationId: a.id,
        role: AiMessageRole.user,
        parts: const [
          TextPart('So sánh '),
          DataPart(
            source: DataSource.album,
            text: 'hidden tracks',
            display: '@Divide',
          ),
        ],
      ),
    );
    Future<List<int>> ids(String needle) async => [
      for (final c in await store.search(needle)) c.id,
    ];
    expect(await ids('divide'), [a.id]);
    expect(await ids('sánh @Divide'), [a.id]);
    expect(await ids('hidden'), isEmpty);
  });

  test('search ignores json syntax and tool rows', () async {
    final a = await newChat(store);
    await addUser(store, a.id, 'hello');
    expect(await store.search('tool_call'), isEmpty);
    expect(await store.search('"t"'), isEmpty);
  });

  test('search finds a match past the first page of rows', () async {
    // A whole page of a chat its title already matched, then another chat.
    final a = await newChat(store, title: 'Needle');
    for (var i = 0; i < 500; i++) {
      await addUser(store, a.id, 'needle $i');
    }
    final b = await newChat(store);
    await addUser(store, b.id, 'needle');
    expect([
      for (final c in await store.search('needle')) c.id,
    ], unorderedEquals([a.id, b.id]));
  });

  test('search never matches the provider blob', () async {
    final a = await newChat(store);
    await addUser(store, a.id);
    await toolRound(store, a.id, callId: 'c1', blob: '{"sig":"needle"}');
    expect(await store.search('needle'), isEmpty);
  });

  test('search reads only live text of an undecodable row', () async {
    final a = await newChat(store);
    final id = await addStreaming(store, a.id, live: 'shown words');
    await db.customStatement(
      'UPDATE ai_messages SET parts_json = ? WHERE id = ?',
      ['not parts, hidden words', id],
    );
    expect(await store.search('hidden'), isEmpty);
    expect([for (final c in await store.search('shown')) c.id], [a.id]);
  });

  test('search asks only for the columns and rows it reads', () async {
    final a = await newChat(store, title: 'Needle');
    await addUser(store, a.id);
    final selects = _Selects();
    await db.runWithInterceptor(
      () => store.search('needle'),
      interceptor: selects,
    );
    // Every page of the message scan.
    final scan = selects.sql.where((s) => s.contains('live_text')).join();
    expect(scan, contains('LIMIT'));
    expect(scan, isNot(contains('provider_json')));
    expect(scan, isNot(contains('NOT IN')));
  });

  test('paged read returns one page before seq', () async {
    final chat = await newChat(store);
    for (var i = 0; i < 120; i++) {
      await addUser(store, chat.id, 'm$i');
    }
    final last = await store.messages(chat.id, limit: 50);
    expect([last.first.message.seq, last.last.message.seq], [71, 120]);
    final before = await store.messages(
      chat.id,
      beforeSeq: last.first.message.seq,
      limit: 50,
    );
    expect([before.first.message.seq, before.last.message.seq], [21, 70]);
    final first = await store.messages(chat.id, beforeSeq: 21, limit: 50);
    expect(first, hasLength(20));
  });

  test('stats counts bytes and refreshes on delete', () async {
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    final s = container.read(aiConversationStoreProvider);
    container.listen(aiChatStatsProvider, (_, _) {});

    final chat = await s.create(title: 'T', permission: AiPermission.auto);
    final parts = encodeParts(const [TextPart('héllo')]);
    await s.append(
      NewAiMessage(
        conversationId: chat.id,
        role: AiMessageRole.assistant,
        state: AiMessageState.streaming,
        parts: const [TextPart('héllo')],
        liveText: 'tạ',
      ),
    );
    await Future<void>.delayed(Duration.zero);
    var stats = await container.read(aiChatStatsProvider.future);
    expect(stats.conversations, 1);
    // parts JSON + live text, counted in UTF-8 bytes ('ạ' is 3 bytes).
    expect(stats.bytes, utf8Size(parts) + utf8Size('tạ'));

    await s.delete(chat.id);
    await Future<void>.delayed(Duration.zero);
    stats = await container.read(aiChatStatsProvider.future);
    expect((stats.conversations, stats.bytes), (0, 0));
  });

  test('stats ignore the empty conversation the chat reopens', () async {
    final a = await newChat(store);
    await addUser(store, a.id);
    expect((await store.stats()).conversations, 1);
    // What the session does after deleteAll: reopen an empty conversation.
    await store.deleteAll();
    await newChat(store);
    final stats = await store.stats();
    expect((stats.conversations, stats.bytes), (0, 0));
  });
}
