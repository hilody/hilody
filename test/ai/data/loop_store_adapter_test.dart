import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/data/loop_store_adapter.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/input/chat_input_builder.dart';
import 'package:hilody/src/ai/domain/loop/loop_ports.dart';
import 'package:hilody/src/database/database.dart';

import 'conversation_store_fixtures.dart';

const _binding = ChatBinding(
  installId: 'plug',
  installGeneration: 1,
  pluginVersion: 3,
  model: 'm1',
);

void main() {
  late AppDatabase db;
  late ConversationStore store;
  late LoopStoreAdapter adapter;
  late int chat;

  setUp(() async {
    db = openDb();
    store = ConversationStore(
      db,
      limits: const ConversationStoreLimits(partsJsonBytes: 2000),
    );
    adapter = LoopStoreAdapter(store);
    chat = (await newChat(store)).id;
  });
  tearDown(() async {
    store.dispose();
    await db.close();
  });

  test('beginRound appends only when the transcript has not moved', () async {
    await adapter.appendUser(chat, const [TextPart('hi')]);
    final revision = await store.latestSeq(chat);
    expect(revision, 1);

    final id = await adapter.beginRound(
      chat,
      expectedRevision: revision,
      binding: _binding,
    );
    expect(id, isNotNull);
    final stored = (await store.message(id!))!.message;
    expect(stored.state, AiMessageState.streaming);
    expect(stored.installId, 'plug');
    expect(stored.pluginVersion, 3);
    expect(stored.model, 'm1');

    // The same revision is stale now: a second round is refused.
    expect(
      await adapter.beginRound(
        chat,
        expectedRevision: revision,
        binding: _binding,
      ),
      isNull,
    );
    expect(await store.latestSeq(chat), 2);
  });

  test('two rounds racing for one revision: exactly one wins', () async {
    await adapter.appendUser(chat, const [TextPart('hi')]);
    final results = await Future.wait([
      for (var i = 0; i < 4; i++)
        adapter.beginRound(chat, expectedRevision: 1, binding: _binding),
    ]);
    expect(results.where((id) => id != null), hasLength(1));
    expect(await store.messages(chat), hasLength(2));
  });

  test('history carries the blob text of every row', () async {
    await adapter.appendUser(chat, const [TextPart('hi')]);
    final id = (await adapter.beginRound(
      chat,
      expectedRevision: 1,
      binding: _binding,
    ))!;
    await adapter.completeRound(
      id,
      parts: const [TextPart('yo')],
      blob: '{"b":1}',
    );
    final history = await adapter.history(chat);
    expect(history.map((r) => r.message.role), [
      AiMessageRole.user,
      AiMessageRole.assistant,
    ]);
    expect(history.last.providerJson, '{"b":1}');
  });

  test('completeRound returns null once the message left streaming', () async {
    await adapter.appendUser(chat, const [TextPart('hi')]);
    final id = (await adapter.beginRound(
      chat,
      expectedRevision: 1,
      binding: _binding,
    ))!;
    expect(await adapter.endRound(id, to: AiMessageState.stopped), isTrue);
    expect(
      await adapter.completeRound(id, parts: const [TextPart('x')]),
      isNull,
    );
    expect(await adapter.updateLiveText(id, 'late'), isFalse);
  });

  test('a row over the size cap throws LoopStoreTooLarge', () async {
    await adapter.appendUser(chat, const [TextPart('hi')]);
    final id = (await adapter.beginRound(
      chat,
      expectedRevision: 1,
      binding: _binding,
    ))!;
    await expectLater(
      adapter.completeRound(id, parts: [TextPart('x' * 5000)]),
      throwsA(isA<LoopStoreTooLarge>()),
    );
    expect((await store.message(id))!.message.state, AiMessageState.error);
  });

  test('transition stores the error code and kind only', () async {
    final round = await toolRound(store, chat, callId: 'c1');
    await adapter.transition(
      round.card,
      from: AiMessageState.allowed,
      to: AiMessageState.running,
    );
    await adapter.transition(
      round.card,
      from: AiMessageState.running,
      to: AiMessageState.error,
      error: const LoopError(code: 'limit_reached', kind: 'invalidResponse'),
    );
    final row = (await store.message(round.card))!;
    expect(row.error?.code, 'limit_reached');
    expect(row.error?.kind, 'invalidResponse');
  });

  test('stampPluginVersion updates the stored version', () async {
    final id = await addStreaming(store, chat);
    expect(await adapter.stampPluginVersion(id, 9), isTrue);
    expect((await store.message(id))!.message.pluginVersion, 9);
    expect(await adapter.stampPluginVersion(id + 100, 9), isFalse);
  });

  test('approve moves only a pending card', () async {
    final round = await toolRound(
      store,
      chat,
      callId: 'c1',
      needsConfirm: true,
    );
    expect(await adapter.approve(round.card, approvalHash: 'h'), isTrue);
    expect(await adapter.approve(round.card, approvalHash: 'h'), isFalse);
    final card = (await store.message(round.card))!.message;
    expect(card.state, AiMessageState.allowed);
    expect(
      card.parts.whereType<ConfirmPart>().single.status,
      ConfirmStatus.allowed,
    );
  });

  test('completeRound maps terminal CardDraft outcomes', () async {
    await adapter.appendUser(chat, const [TextPart('hi')]);
    final id = (await adapter.beginRound(
      chat,
      expectedRevision: 1,
      binding: _binding,
    ))!;
    final commit = (await adapter.completeRound(
      id,
      parts: [call('c1'), call('c2')],
      calls: [
        CardDraft(
          call: call('c1'),
          terminal: (
            state: AiMessageState.skipped,
            text: 'not run: unknown tool',
            limit: false,
          ),
        ),
        CardDraft(
          call: call('c2'),
          terminal: (
            state: AiMessageState.error,
            text: 'limit reached',
            limit: true,
          ),
        ),
      ],
    ))!;
    final c1 = (await store.message(commit.cardIds[0]))!;
    final c2 = (await store.message(commit.cardIds[1]))!;
    expect(c1.message.state, AiMessageState.skipped);
    expect(c1.error, isNull);
    expect(c2.message.state, AiMessageState.error);
    expect(c2.error, const AiStoredError.local('limit_reached'));
    expect(
      c2.message.parts.whereType<ErrorPart>().single.code,
      'limit_reached',
    );
  });

  test(
    'startCall maps notApproved in ask mode without approval hash',
    () async {
      await addUser(store, chat);
      final round = await toolRound(store, chat, callId: 'c1');
      expect(
        await adapter.startCall(round.card, write: true),
        CallStart.notApproved,
      );
    },
  );

  test('closeOpenCards delegates and translates AiStoreTooLarge to '
      'LoopStoreTooLarge', () async {
    await addUser(store, chat, 'hi');
    final round = await toolRound(store, chat, callId: 'c1');

    await expectLater(
      adapter.closeOpenCards(
        chat,
        skipParts: (_) => const [TextPart('never')],
        appendUser: [TextPart('x' * 5000)],
      ),
      throwsA(isA<LoopStoreTooLarge>()),
    );
    expect(
      (await store.message(round.card))!.message.state,
      AiMessageState.allowed,
    );

    final userId = await adapter.closeOpenCards(
      chat,
      skipParts: (_) => null,
      appendUser: const [TextPart('next')],
    );
    expect(userId, isNotNull);
    expect(
      (await store.message(round.card))!.message.state,
      AiMessageState.skipped,
    );
    expect((await store.message(userId!))!.message.role, AiMessageRole.user);
  });

  test('putRunningPart delegates and translates AiStoreTooLarge to LoopStoreTooLarge', () async {
    await addUser(store, chat, 'hi');
    final round = await toolRound(store, chat, callId: 'c1');
    await store.transition(
      round.card,
      from: AiMessageState.allowed,
      to: AiMessageState.running,
    );
    const ok = SentPart(callId: 'c1', state: SentState.started);
    expect(await adapter.putRunningPart(round.card, ok), isTrue);
    expect(await adapter.sentParts(chat), [ok]);

    await expectLater(
      adapter.putRunningPart(
        round.card,
        SentPart(
          callId: 'c1',
          state: SentState.started,
          runs: [
            SentRun(
              script: 'search',
              fields: [SentField(label: 'query', value: 'x' * 5000)],
            ),
          ],
        ),
      ),
      throwsA(isA<LoopStoreTooLarge>()),
    );
  });
}
