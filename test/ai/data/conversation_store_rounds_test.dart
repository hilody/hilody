import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/database/database.dart';

import 'conversation_store_fixtures.dart';

void main() {
  late AppDatabase db;
  late ConversationStore store;
  late int chat;

  setUp(() async {
    db = openDb();
    store = ConversationStore(db);
    chat = (await newChat(store)).id;
  });
  tearDown(() async {
    store.dispose();
    await db.close();
  });

  Future<AiMessageRow> row(int id) =>
      (db.select(db.aiMessages)..where((m) => m.id.equals(id))).getSingle();

  group('completeRound', () {
    test(
      'inserts cards and completes the message in one transaction',
      () async {
        await addUser(store, chat);
        final a = await addStreaming(store, chat, live: 'partial');
        final r = await store.completeRound(
          messageId: a,
          finalParts: [const TextPart('done'), call('c1'), call('c2')],
          blob: '{"sig":1}',
          calls: [
            ToolCardDraft(call: call('c1'), needsConfirm: true),
            ToolCardDraft(call: call('c2'), needsConfirm: false),
          ],
        );
        expect(r.won, isTrue);
        expect(r.cardIds, hasLength(2));
        final msg = await row(a);
        expect(msg.state, 'complete');
        expect(msg.liveText, isNull);
        expect(msg.providerJson, '{"sig":1}');
        final ask = (await store.message(r.cardIds[0]))!;
        final auto = (await store.message(r.cardIds[1]))!;
        expect(ask.message.state, AiMessageState.pending);
        expect(ask.message.role, AiMessageRole.tool);
        expect(ask.message.parts, [
          call('c1'),
          const ConfirmPart(callId: 'c1', status: ConfirmStatus.pending),
        ]);
        expect(auto.message.state, AiMessageState.allowed);
        expect(auto.message.parts, [call('c2')]);
        expect(auto.message.seq, ask.message.seq + 1);
      },
    );

    test('a second completeRound on the same message is lost', () async {
      final a = await addStreaming(store, chat);
      await store.completeRound(
        messageId: a,
        finalParts: const [TextPart('1')],
      );
      final again = await store.completeRound(
        messageId: a,
        finalParts: const [TextPart('2')],
        calls: [ToolCardDraft(call: call('c'), needsConfirm: false)],
      );
      expect(again.won, isFalse);
      expect((await store.message(a))!.message.parts, [const TextPart('1')]);
      expect(await store.messages(chat), hasLength(1));
    });

    test('kill after completeRound, before any tool: cards present, nothing running', () async {
      final a = await addStreaming(store, chat);
      await store.completeRound(
        messageId: a,
        finalParts: [call('c1')],
        blob: '{"b":1}',
        calls: [ToolCardDraft(call: call('c1'), needsConfirm: false)],
      );
      final sweep = await store.sweepAfterCrash();
      expect((sweep.stopped, sweep.unknown), (0, 0));
      final states = [
        for (final m in await store.messages(chat)) m.message.state,
      ];
      expect(states, [AiMessageState.complete, AiMessageState.allowed]);
    });

    test('blob over 256 KiB is replaced by a marker and flagged', () async {
      final a = await addStreaming(store, chat);
      final r = await store.completeRound(
        messageId: a,
        finalParts: const [TextPart('x')],
        blob: 'b' * (256 * 1024 + 1),
      );
      expect(r.blobTooLarge, isTrue);
      final m = (await store.message(a))!;
      expect(m.blobTooLarge, isTrue);
      expect(m.message.state, AiMessageState.complete);
    });

    test(
      'row over 1 MiB raises AiStoreTooLarge and marks the turn error',
      () async {
        await addUser(store, chat);
        final a = await addStreaming(store, chat);
        await expectLater(
          store.completeRound(
            messageId: a,
            finalParts: [TextPart('x' * (1024 * 1024 + 10))],
            calls: [ToolCardDraft(call: call('c'), needsConfirm: false)],
          ),
          throwsA(isA<AiStoreTooLarge>()),
        );
        final m = (await store.message(a))!;
        expect(m.message.state, AiMessageState.error);
        expect(m.error?.code, 'too_large');
        expect(m.message.parts, const [
          ErrorPart(code: 'too_large', kind: 'invalidResponse'),
        ]);
        expect(await store.messages(chat), hasLength(2), reason: 'no card');
      },
    );

    test(
      'lost completeRound over parts cap returns lost without overwriting row',
      () async {
        await addUser(store, chat);
        final a = await addStreaming(store, chat, live: 'partial');
        await store.transition(
          a,
          from: AiMessageState.streaming,
          to: AiMessageState.stopped,
        );
        final lost = await store.completeRound(
          messageId: a,
          finalParts: [TextPart('x' * (1024 * 1024 + 10))],
          blob: 'b' * (300 * 1024),
          calls: [ToolCardDraft(call: call('c'), needsConfirm: false)],
        );
        expect(lost.won, isFalse);
        expect(lost.cardIds, isEmpty);
        final m = (await store.message(a))!;
        expect(m.message.state, AiMessageState.stopped);
        expect(m.error, isNull);
        expect(m.message.parts, isEmpty);
        expect(await store.messages(chat), hasLength(2));
      },
    );

    test('blobs that cannot fit roll the round back and mark error', () async {
      final tiny = ConversationStore(
        db,
        limits: const ConversationStoreLimits(
          blobBytes: 100,
          conversationBlobBytes: 150,
        ),
      );
      addTearDown(tiny.dispose);
      await addUser(tiny, chat);
      final a = await addStreaming(tiny, chat);
      // One turn only: nothing older to flatten, so 200 B cannot fit in 150.
      final first = await addStreaming(tiny, chat);
      await tiny.completeRound(
        messageId: first,
        finalParts: const [],
        blob: 'a' * 90,
      );
      await expectLater(
        tiny.completeRound(
          messageId: a,
          finalParts: [call('c')],
          blob: 'b' * 90,
          calls: [ToolCardDraft(call: call('c'), needsConfirm: false)],
        ),
        throwsA(isA<AiStoreTooLarge>()),
      );
      final marked = (await tiny.message(a))!;
      expect(marked.message.state, AiMessageState.error);
      expect(marked.error?.code, 'too_large');
      expect(marked.message.parts, const [
        ErrorPart(code: 'too_large', kind: 'invalidResponse'),
      ]);
      expect(
        (await tiny.messages(chat))
            .where((m) => m.message.role == AiMessageRole.tool),
        isEmpty,
      );
    });

    test('inserts terminal drafts directly in skipped or error state in one '
        'transaction', () async {
      await addUser(store, chat);
      final a = await addStreaming(store, chat, live: 'partial');
      final r = await store.completeRound(
        messageId: a,
        finalParts: [
          const TextPart('done'),
          call('c1'),
          call('c2'),
          call('c3'),
        ],
        blob: '{"sig":1}',
        calls: [
          ToolCardDraft(
            call: call('c1'),
            terminal: (
              state: AiMessageState.skipped,
              text: 'not run: unknown tool',
              limit: false,
            ),
          ),
          ToolCardDraft(
            call: call('c2'),
            terminal: (
              state: AiMessageState.error,
              text: 'none of the ids is a song in the library: 99',
              limit: false,
            ),
          ),
          ToolCardDraft(
            call: call('c3'),
            terminal: (
              state: AiMessageState.error,
              text: 'limit reached',
              limit: true,
            ),
          ),
        ],
      );

      expect(r.won, isTrue);
      expect(r.cardIds, hasLength(3));
      expect((await row(a)).state, 'complete');

      final skipped = (await store.message(r.cardIds[0]))!;
      expect(skipped.message.state, AiMessageState.skipped);
      expect(skipped.error, isNull);
      expect(skipped.message.parts, [
        call('c1'),
        ToolResultPart(
          id: 'c1',
          name: 'search_library',
          isError: true,
          content: const [TextPart('not run: unknown tool')],
        ),
      ]);

      final err = (await store.message(r.cardIds[1]))!;
      expect(err.message.state, AiMessageState.error);
      expect(err.error, isNull);
      expect(err.message.parts, [
        call('c2'),
        ToolResultPart(
          id: 'c2',
          name: 'search_library',
          isError: true,
          content: const [
            TextPart('none of the ids is a song in the library: 99'),
          ],
        ),
      ]);

      final limited = (await store.message(r.cardIds[2]))!;
      expect(limited.message.state, AiMessageState.error);
      expect(limited.error, const AiStoredError.local('limit_reached'));
      expect(limited.message.parts, [
        call('c3'),
        ToolResultPart(
          id: 'c3',
          name: 'search_library',
          isError: true,
          content: const [TextPart('limit reached')],
        ),
        const ErrorPart(code: 'limit_reached', kind: 'invalidResponse'),
      ]);

      // Terminal rows are ignored by openToolCards and the crash sweep.
      expect(await store.openToolCards(chat), isEmpty);
      final sweep = await store.sweepAfterCrash();
      expect((sweep.stopped, sweep.unknown), (0, 0));
    });

    test('lost completeRound with terminal drafts writes nothing', () async {
      final a = await addStreaming(store, chat);
      await store.transition(
        a,
        from: AiMessageState.streaming,
        to: AiMessageState.stopped,
      );
      final lost = await store.completeRound(
        messageId: a,
        finalParts: [call('c1')],
        calls: [
          ToolCardDraft(
            call: call('c1'),
            terminal: (
              state: AiMessageState.error,
              text: 'limit reached',
              limit: true,
            ),
          ),
        ],
      );

      expect(lost.won, isFalse);
      expect(lost.cardIds, isEmpty);
      expect((await store.message(a))!.message.state, AiMessageState.stopped);
      expect(await store.messages(chat), hasLength(1));
    });

    test(
      'blob over cap skips runnable and limit drafts atomically and preserves '
      'non-limit terminal refusals',
      () async {
        await addUser(store, chat);
        final a = await addStreaming(store, chat, live: 'partial');
        final r = await store.completeRound(
          messageId: a,
          finalParts: [
            const TextPart('looking'),
            call('c1'),
            call('c2'),
            call('c3'),
            call('c4'),
            call('c5'),
          ],
          blob: 'b' * (256 * 1024 + 1),
          calls: [
            ToolCardDraft(call: call('c1'), needsConfirm: false),
            ToolCardDraft(call: call('c2'), needsConfirm: true),
            ToolCardDraft(
              call: call('c3'),
              terminal: (
                state: AiMessageState.error,
                text: 'limit reached',
                limit: true,
              ),
            ),
            ToolCardDraft(
              call: call('c4'),
              terminal: (
                state: AiMessageState.skipped,
                text: 'not run: unknown tool',
                limit: false,
              ),
            ),
            ToolCardDraft(
              call: call('c5'),
              terminal: (
                state: AiMessageState.error,
                text: 'none of the ids is a song in the library: 99',
                limit: false,
              ),
            ),
          ],
        );

        expect(r.won, isTrue);
        expect(r.blobTooLarge, isTrue);
        expect(r.cardIds, hasLength(5));
        expect(await store.openToolCards(chat), isEmpty);

        final assistant = (await store.message(a))!;
        expect(assistant.message.state, AiMessageState.error);
        expect(assistant.blobTooLarge, isTrue);
        expect(assistant.error, const AiStoredError.local('too_large'));
        expect(
          assistant.message.parts.whereType<ErrorPart>().single,
          const ErrorPart(code: 'too_large', kind: 'invalidResponse'),
        );

        final readCard = (await store.message(r.cardIds[0]))!;
        expect(readCard.message.state, AiMessageState.skipped);
        expect(readCard.error, isNull);
        expect(readCard.message.parts, [
          call('c1'),
          errorResult(call('c1'), tooLargeSkippedText),
        ]);

        final askCard = (await store.message(r.cardIds[1]))!;
        expect(askCard.message.state, AiMessageState.skipped);
        expect(askCard.error, isNull);
        expect(askCard.message.parts, [
          call('c2'),
          const ConfirmPart(
            callId: 'c2',
            status: ConfirmStatus.denied,
            reason: 'too_large',
          ),
          errorResult(call('c2'), tooLargeSkippedText),
        ]);

        // Too-large wins over preview limit: no ErrorPart(limit_reached).
        final limitCard = (await store.message(r.cardIds[2]))!;
        expect(limitCard.message.state, AiMessageState.skipped);
        expect(limitCard.error, isNull);
        expect(limitCard.message.parts.whereType<ErrorPart>(), isEmpty);
        expect(limitCard.message.parts, [
          call('c3'),
          errorResult(call('c3'), tooLargeSkippedText),
        ]);

        // Non-limit terminal refusals keep their own state and text (OP-2).
        final parserRefusal = (await store.message(r.cardIds[3]))!;
        expect(parserRefusal.message.state, AiMessageState.skipped);
        expect(parserRefusal.message.parts, [
          call('c4'),
          errorResult(call('c4'), 'not run: unknown tool'),
        ]);

        final previewRefusal = (await store.message(r.cardIds[4]))!;
        expect(previewRefusal.message.state, AiMessageState.error);
        expect(previewRefusal.message.parts, [
          call('c5'),
          errorResult(
            call('c5'),
            'none of the ids is a song in the library: 99',
          ),
        ]);
      },
    );

    test(
      'stopped assistant with oversized terminal result returns lost without '
      'throwing or writing',
      () async {
        final a = await addStreaming(store, chat);
        await store.transition(
          a,
          from: AiMessageState.streaming,
          to: AiMessageState.stopped,
        );

        final lost = await store.completeRound(
          messageId: a,
          finalParts: [call('c1')],
          calls: [
            ToolCardDraft(
              call: call('c1'),
              terminal: (
                state: AiMessageState.error,
                text: 'x' * (1024 * 1024 + 10),
                limit: false,
              ),
            ),
          ],
        );

        expect(lost.won, isFalse);
        expect(lost.cardIds, isEmpty);
        final msg = (await store.message(a))!;
        expect(msg.message.state, AiMessageState.stopped);
        expect(msg.error, isNull);
        expect(await store.messages(chat), hasLength(1));
      },
    );

    test(
      'rollback on transaction failure with mixed drafts inserts nothing',
      () async {
        final tiny = ConversationStore(
          db,
          limits: const ConversationStoreLimits(
            blobBytes: 100,
            conversationBlobBytes: 150,
          ),
        );
        addTearDown(tiny.dispose);
        await addUser(tiny, chat);
        final first = await addStreaming(tiny, chat);
        await tiny.completeRound(
          messageId: first,
          finalParts: const [],
          blob: 'a' * 90,
        );
        final a = await addStreaming(tiny, chat);
        await expectLater(
          tiny.completeRound(
            messageId: a,
            finalParts: [call('c1'), call('c2'), call('c3'), call('c4')],
            blob: 'b' * 90,
            calls: [
              ToolCardDraft(
                call: call('c1'),
                terminal: (
                  state: AiMessageState.skipped,
                  text: 'not run: unknown tool',
                  limit: false,
                ),
              ),
              ToolCardDraft(
                call: call('c2'),
                terminal: (
                  state: AiMessageState.error,
                  text: 'limit reached',
                  limit: true,
                ),
              ),
              ToolCardDraft(call: call('c3'), needsConfirm: false),
              ToolCardDraft(call: call('c4'), needsConfirm: true),
            ],
          ),
          throwsA(isA<AiStoreTooLarge>()),
        );
        final msg = (await tiny.message(a))!;
        expect(msg.message.state, AiMessageState.error);
        expect(msg.error?.code, 'too_large');
        expect(
          (await tiny.messages(chat))
              .where((m) => m.message.role == AiMessageRole.tool),
          isEmpty,
        );
        expect(await tiny.openToolCards(chat), isEmpty);
      },
    );
  });

  group('live text', () {
    test('update after completion does not change the row', () async {
      final a = await addStreaming(store, chat, live: 'a');
      expect(await store.updateLiveText(a, 'ab'), isTrue);
      await store.completeRound(
        messageId: a,
        finalParts: const [TextPart('ab')],
      );
      expect(await store.updateLiveText(a, 'late'), isFalse);
      expect((await row(a)).liveText, isNull);
    });

    test(
      'over 256 KiB is truncated on a character boundary and marked',
      () async {
        final a = await addStreaming(store, chat);
        await store.updateLiveText(a, 'ạ' * 200000);
        final m = (await store.message(a))!;
        expect(m.liveTextTruncated, isTrue);
        final text = m.message.liveText!;
        expect(utf8.encode(text).length, lessThanOrEqualTo(256 * 1024));
        expect(text, endsWith(liveTextTruncationMarker));
        expect(text.contains('�'), isFalse);
        // A longer text later stores the same cut text.
        await store.updateLiveText(a, 'ạ' * 300000);
        expect((await store.message(a))!.message.liveText, text);
      },
    );

    test('a short text is stored as it is', () async {
      final a = await addStreaming(store, chat);
      await store.updateLiveText(a, 'xin chào');
      final m = (await store.message(a))!;
      expect(m.message.liveText, 'xin chào');
      expect(m.liveTextTruncated, isFalse);
    });
  });

  group('transitions', () {
    test('pending to allowed succeeds once for two callers', () async {
      final a = await addStreaming(store, chat);
      final r = await store.completeRound(
        messageId: a,
        finalParts: [call('c')],
        calls: [ToolCardDraft(call: call('c'), needsConfirm: true)],
      );
      final id = r.cardIds.single;
      final results = await Future.wait([
        store.resolveConfirm(id, ConfirmStatus.allowed),
        store.transition(
          id,
          from: AiMessageState.pending,
          to: AiMessageState.allowed,
        ),
      ]);
      expect(results.where((x) => x), hasLength(1));
      expect((await store.message(id))!.message.state, AiMessageState.allowed);
    });

    test('an Allow keeps the hash of the call it was given for', () async {
      final a = await addStreaming(store, chat);
      final r = await store.completeRound(
        messageId: a,
        finalParts: [call('c')],
        calls: [ToolCardDraft(call: call('c'), needsConfirm: true)],
      );
      final id = r.cardIds.single;
      await store.resolveConfirm(id, ConfirmStatus.allowed, approvalHash: 'h1');
      final confirm = (await store.message(id))!.message.parts
          .whereType<ConfirmPart>()
          .single;
      expect(confirm.status, ConfirmStatus.allowed);
      expect(confirm.approvalHash, 'h1');
    });

    test('a denied answer skips the card and keeps the reason', () async {
      final a = await addStreaming(store, chat);
      final r = await store.completeRound(
        messageId: a,
        finalParts: [call('c')],
        calls: [ToolCardDraft(call: call('c'), needsConfirm: true)],
      );
      final id = r.cardIds.single;
      expect(
        await store.resolveConfirm(id, ConfirmStatus.deniedByNewMessage),
        isTrue,
      );
      expect(await store.resolveConfirm(id, ConfirmStatus.allowed), isFalse);
      final m = (await store.message(id))!.message;
      expect(m.state, AiMessageState.skipped);
      expect(
        m.parts.whereType<ConfirmPart>().single.status,
        ConfirmStatus.deniedByNewMessage,
      );
    });

    test('allowed runs to done once; the result is stored', () async {
      final a = await addStreaming(store, chat);
      final r = await store.completeRound(
        messageId: a,
        finalParts: [call('c')],
        calls: [ToolCardDraft(call: call('c'), needsConfirm: false)],
      );
      final id = r.cardIds.single;
      expect(
        await store.transition(
          id,
          from: AiMessageState.allowed,
          to: AiMessageState.running,
        ),
        isTrue,
      );
      expect(
        await store.transition(
          id,
          from: AiMessageState.allowed,
          to: AiMessageState.skipped,
        ),
        isFalse,
      );
      final result = ToolResultPart(
        id: 'c',
        name: 'search_library',
        content: const [TextPart('ok')],
      );
      expect(
        await store.transition(
          id,
          from: AiMessageState.running,
          to: AiMessageState.done,
          parts: [result],
        ),
        isTrue,
      );
      expect(
        await store.transition(
          id,
          from: AiMessageState.running,
          to: AiMessageState.done,
        ),
        isFalse,
      );
      expect((await store.message(id))!.message.parts, [result]);
    });

    test('an illegal move throws', () async {
      final a = await addStreaming(store, chat);
      expect(
        () => store.transition(
          a,
          from: AiMessageState.streaming,
          to: AiMessageState.running,
        ),
        throwsArgumentError,
      );
      expect(
        () => store.transition(
          a,
          from: AiMessageState.complete,
          to: AiMessageState.error,
        ),
        throwsArgumentError,
      );
    });

    test('a tool result over 1 MiB marks the row error and throws', () async {
      final a = await addStreaming(store, chat);
      final r = await store.completeRound(
        messageId: a,
        finalParts: [call('c')],
        calls: [ToolCardDraft(call: call('c'), needsConfirm: false)],
      );
      final id = r.cardIds.single;
      await store.transition(
        id,
        from: AiMessageState.allowed,
        to: AiMessageState.running,
      );
      await expectLater(
        store.transition(
          id,
          from: AiMessageState.running,
          to: AiMessageState.done,
          parts: [
            ToolResultPart(
              id: 'c',
              name: 'n',
              content: [TextPart('y' * (1024 * 1024))],
            ),
          ],
        ),
        throwsA(isA<AiStoreTooLarge>()),
      );
      final m = (await store.message(id))!;
      expect(m.message.state, AiMessageState.error);
      expect(m.error?.code, 'too_large');
    });

    test('streaming ends as stopped keeping its live text', () async {
      final a = await addStreaming(store, chat, live: 'half');
      expect(
        await store.transition(
          a,
          from: AiMessageState.streaming,
          to: AiMessageState.stopped,
        ),
        isTrue,
      );
      final m = (await store.message(a))!.message;
      expect((m.state, m.liveText), (AiMessageState.stopped, 'half'));
    });
  });

  group('errors', () {
    test('error text after the code is not persisted', () async {
      final a = await addStreaming(store, chat);
      final err = AiStoredError.fromPlugin(
        'ai:rate_limit: quota exceeded for key sk-SECRET123 in project p',
        kind: 'rateLimited',
        retryAfterSec: 30,
      );
      expect(
        await store.transition(
          a,
          from: AiMessageState.streaming,
          to: AiMessageState.error,
          error: err,
        ),
        isTrue,
      );
      final raw = (await row(a)).errorJson!;
      expect(raw, isNot(contains('SECRET')));
      expect(raw, isNot(contains('quota exceeded')));
      expect(jsonDecode(raw), {
        'code': 'rate_limit',
        'kind': 'rateLimited',
        'retryAfterSec': 30,
      });
      expect((await store.message(a))!.error, err);
    });

    test('unknown code or kind becomes server; a bad retry is dropped', () {
      final e = AiStoredError.fromPlugin(
        'ai:weird_thing: text',
        kind: 'bogus',
        retryAfterSec: -1,
      );
      expect((e.code, e.kind, e.retryAfterSec), ('server', 'server', null));
      expect(AiStoredError.fromPlugin('no prefix').code, 'server');
      expect(AiStoredError.tryParse('not json'), isNull);
    });
  });

  group('closeOpenCards', () {
    test('closes open cards, quarantines rows without a call part, heals running '
        'to unknown, appends user row, and notifies once', () async {
      final other = (await newChat(store)).id;
      await addUser(store, other, 'other');
      final otherRound = await toolRound(store, other, callId: 'oc1');
      await store.transition(
        otherRound.card,
        from: AiMessageState.allowed,
        to: AiMessageState.running,
      );

      await addUser(store, chat, 'go');
      final a = await addStreaming(store, chat);
      final c1 = call('t1-r1-0');
      final c2 = call('t1-r1-1');
      final c3 = call('t1-r1-2');
      final committed = await store.completeRound(
        messageId: a,
        finalParts: [const TextPart('x'), c1, c2, c3],
        blob: '{"b":1}',
        calls: [
          ToolCardDraft(call: c1, needsConfirm: false),
          ToolCardDraft(call: c2, needsConfirm: true),
          ToolCardDraft(call: c3, needsConfirm: false),
        ],
      );
      // Move c3 to running; add a malformed open row with an UnknownPart
      // (no ToolCallPart).
      await store.transition(
        committed.cardIds[2],
        from: AiMessageState.allowed,
        to: AiMessageState.running,
      );
      const unknownPart = UnknownPart({'type': 'future_part', 'x': 1});
      final corrupt = await store.append(
        NewAiMessage(
          conversationId: chat,
          role: AiMessageRole.tool,
          state: AiMessageState.allowed,
          parts: [unknownPart],
        ),
      );

      // Drain setup notifications, then count notifications of closeOpenCards.
      await Future<void>.delayed(Duration.zero);
      var notifies = 0;
      final sub = store.changes.listen((_) => notifies++);
      addTearDown(sub.cancel);

      final userId = await store.closeOpenCards(
        chat,
        skipParts: (card) {
          final c = callOf(card);
          if (c == null) return null;
          return skippedParts(
            card,
            c,
            interruptedSkippedText,
            reason: 'interrupted',
          );
        },
        appendUser: const [TextPart('next turn')],
      );
      await Future<void>.delayed(Duration.zero);

      expect(notifies, 1);
      expect(userId, isNotNull);

      final r1 = (await store.message(committed.cardIds[0]))!.message;
      final r2 = (await store.message(committed.cardIds[1]))!.message;
      final r3 = (await store.message(committed.cardIds[2]))!.message;
      final rq = (await store.message(corrupt.message.id))!.message;
      final user = (await store.message(userId!))!.message;

      expect(r1.state, AiMessageState.skipped);
      expect(resultTextOf(r1), interruptedSkippedText);
      expect(r2.state, AiMessageState.skipped);
      expect(resultTextOf(r2), interruptedSkippedText);
      expect(confirmOf(r2)?.reason, 'interrupted');
      expect(r3.state, AiMessageState.unknown);
      // UnknownPart row was quarantined: state moved to skipped, parts kept.
      expect(rq.state, AiMessageState.skipped);
      expect(rq.parts, [unknownPart]);
      // User row appended in the same transaction.
      expect(user.role, AiMessageRole.user);
      expect(user.state, AiMessageState.complete);
      expect(user.parts, const [TextPart('next turn')]);
      // Other conversation's running row is untouched.
      expect(
        (await store.message(otherRound.card))!.message.state,
        AiMessageState.running,
      );
    });

    test(
      'rolls back every change and stays silent when skipParts throws mid-tx',
      () async {
        await addUser(store, chat, 'go');
        final a = await addStreaming(store, chat);
        final c1 = call('t1-r1-0');
        final c2 = call('t1-r1-1');
        final committed = await store.completeRound(
          messageId: a,
          finalParts: [const TextPart('x'), c1, c2],
          blob: '{"b":1}',
          calls: [
            ToolCardDraft(call: c1, needsConfirm: false),
            ToolCardDraft(call: c2, needsConfirm: true),
          ],
        );
        final corrupt = await store.append(
          NewAiMessage(
            conversationId: chat,
            role: AiMessageRole.tool,
            state: AiMessageState.allowed,
            parts: const [TextPart('orphan')],
          ),
        );
        final r3 = await toolRound(store, chat, callId: 't1-r1-2');
        await store.transition(
          r3.card,
          from: AiMessageState.allowed,
          to: AiMessageState.running,
        );

        final countBefore = (await store.messages(chat)).length;
        await Future<void>.delayed(Duration.zero);
        var notifies = 0;
        final sub = store.changes.listen((_) => notifies++);
        addTearDown(sub.cancel);

        await expectLater(
          store.closeOpenCards(
            chat,
            skipParts: (card) {
              if (card.id == committed.cardIds[1]) {
                throw StateError('boom on card B');
              }
              return skippedParts(
                card,
                callOf(card)!,
                interruptedSkippedText,
                reason: 'interrupted',
              );
            },
            appendUser: const [TextPart('should roll back')],
          ),
          throwsStateError,
        );
        await Future<void>.delayed(Duration.zero);

        expect(notifies, 0);
        expect((await store.messages(chat)).length, countBefore);
        expect(
          (await store.message(committed.cardIds[0]))!.message.state,
          AiMessageState.allowed,
        );
        expect(
          (await store.message(committed.cardIds[1]))!.message.state,
          AiMessageState.pending,
        );
        expect(
          (await store.message(corrupt.message.id))!.message.state,
          AiMessageState.allowed,
        );
        expect(
          (await store.message(r3.card))!.message.state,
          AiMessageState.running,
        );
      },
    );

    test('validates appendUser size before opening transaction (no mutation on '
        'AiStoreTooLarge)', () async {
      final tight = ConversationStore(
        db,
        limits: const ConversationStoreLimits(partsJsonBytes: 512),
      );
      addTearDown(tight.dispose);

      await addUser(tight, chat, 'go');
      final r = await toolRound(tight, chat, callId: 'c1');
      var called = 0;
      await Future<void>.delayed(Duration.zero);
      var notifies = 0;
      final sub = tight.changes.listen((_) => notifies++);
      addTearDown(sub.cancel);

      await expectLater(
        tight.closeOpenCards(
          chat,
          skipParts: (card) {
            called++;
            return skippedParts(card, callOf(card)!, interruptedSkippedText);
          },
          appendUser: [TextPart('x' * 600)],
        ),
        throwsA(isA<AiStoreTooLarge>()),
      );
      await Future<void>.delayed(Duration.zero);

      expect(called, 0);
      expect(notifies, 0);
      expect(
        (await tight.message(r.card))!.message.state,
        AiMessageState.allowed,
      );
    });

    test(
      'returns null and emits no notify when nothing is open and appendUser '
      'is omitted; re-selects pending->allowed cards inside the transaction',
      () async {
        await addUser(store, chat, 'go');
        final r = await toolRound(
          store,
          chat,
          callId: 'c1',
          needsConfirm: true,
        );
        // Move pending -> allowed before closeOpenCards; no ids passed in.
        await store.resolveConfirm(
          r.card,
          ConfirmStatus.allowed,
          approvalHash: 'h1',
        );

        await Future<void>.delayed(Duration.zero);
        var notifies = 0;
        final sub = store.changes.listen((_) => notifies++);
        addTearDown(sub.cancel);

        final first = await store.closeOpenCards(
          chat,
          skipParts: (card) => skippedParts(
            card,
            callOf(card)!,
            interruptedSkippedText,
            reason: 'interrupted',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(first, isNull);
        expect(notifies, 1);
        expect(
          (await store.message(r.card))!.message.state,
          AiMessageState.skipped,
        );

        // Calling again with no open/running rows and no appendUser is quiet.
        final second = await store.closeOpenCards(
          chat,
          skipParts: (_) => throw StateError('no open rows expected'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(second, isNull);
        expect(notifies, 1);
      },
    );

    test('quarantines a card whose skip parts exceed partsJsonBytes instead of '
        'rolling back the transaction (req 10)', () async {
      final tight = ConversationStore(
        db,
        limits: const ConversationStoreLimits(partsJsonBytes: 512),
      );
      addTearDown(tight.dispose);

      await addUser(tight, chat, 'go');
      final a = await addStreaming(tight, chat);
      // Fits comfortably as an open card (~360 bytes), but adding skipped
      // result + batch_stopped parts pushes it over the 512-byte row cap.
      final bigCall = ToolCallPart.parsed(
        id: 't1-r1-0',
        name: 'write_a',
        args: {'payload': 'a' * 260},
      );
      final smallCall = call('t1-r1-1');
      final committed = await tight.completeRound(
        messageId: a,
        finalParts: const [TextPart('x')],
        blob: '{"b":1}',
        calls: [
          ToolCardDraft(call: bigCall, needsConfirm: true),
          ToolCardDraft(call: smallCall, needsConfirm: true),
        ],
      );
      final bigBefore = (await tight.message(committed.cardIds[0]))!.message;

      await Future<void>.delayed(Duration.zero);
      var notifies = 0;
      final sub = tight.changes.listen((_) => notifies++);
      addTearDown(sub.cancel);

      final userId = await tight.closeOpenCards(
        chat,
        skipParts: (card) {
          final c = callOf(card);
          if (c == null) return null;
          return [
            ...skippedParts(
              card,
              c,
              stoppedByUserText,
              status: ConfirmStatus.denied,
              reason: 'stopped',
            ),
            const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
          ];
        },
        appendUser: const [TextPart('next')],
      );
      await Future<void>.delayed(Duration.zero);

      expect(notifies, 1);
      expect(userId, isNotNull);

      final bigAfter = (await tight.message(committed.cardIds[0]))!.message;
      final smallAfter = (await tight.message(committed.cardIds[1]))!.message;
      // Oversize skip fell back to quarantine: state skipped, parts unchanged.
      expect(bigAfter.state, AiMessageState.skipped);
      expect(bigAfter.parts, bigBefore.parts);
      // Normal sibling still got full skip parts and batch_stopped marker.
      expect(smallAfter.state, AiMessageState.skipped);
      expect(resultTextOf(smallAfter), stoppedByUserText);
      expect(confirmOf(smallAfter)?.reason, 'stopped');
      expect(
        smallAfter.parts.whereType<ErrorPart>().single,
        const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
      );
      // User message committed in the same transaction.
      expect((await tight.message(userId!))!.message.parts, const [
        TextPart('next'),
      ]);
    });
  });
}
