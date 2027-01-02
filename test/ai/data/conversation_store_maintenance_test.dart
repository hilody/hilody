import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/tools/item_caps.dart';
import 'package:hilody/src/ai/state/chat_view/message_view.dart';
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

  Future<List<StoredMessage>> all() => store.messages(chat, limit: 1000);

  /// A turn with one tool round (blob [blob]) and a closing text answer.
  Future<int> turnWithTools(
    String tag, {
    String blob = '{"b":1}',
    String install = 'plug',
  }) async {
    final u = await addUser(store, chat, 'q-$tag');
    final round = await toolRound(
      store,
      chat,
      callId: 'c-$tag',
      blob: blob,
      install: install,
    );
    await finishCard(store, round.card, 'c-$tag');
    final end = await addStreaming(store, chat, install: install);
    await store.completeRound(
      messageId: end,
      finalParts: [TextPart('answer-$tag')],
      blob: '{"end":1}',
    );
    return u;
  }

  group('startup sweep', () {
    test('running row becomes unknown', () async {
      final r = await toolRound(store, chat, callId: 'c');
      await store.transition(
        r.card,
        from: AiMessageState.allowed,
        to: AiMessageState.running,
      );
      final sweep = await store.sweepAfterCrash();
      expect(sweep.unknown, 1);
      expect(
        (await store.message(r.card))!.message.state,
        AiMessageState.unknown,
      );
    });

    test('keeps provider blobs and leaves unanswered cards alone', () async {
      final r = await toolRound(
        store,
        chat,
        callId: 'c',
        blob: '{"keep":1}',
        needsConfirm: true,
      );
      await store.sweepAfterCrash();
      expect((await store.message(r.assistant))!.providerJson, '{"keep":1}');
      expect(
        (await store.message(r.card))!.message.state,
        AiMessageState.pending,
      );
    });

    test(
      'streaming row becomes stopped and keeps truncated live text',
      () async {
        final a = await addStreaming(store, chat, live: 'short');
        final big = await addStreaming(store, chat);
        // Written by a build with a larger cap: the sweep cuts it.
        await (db.update(db.aiMessages)..where((m) => m.id.equals(big))).write(
          AiMessagesCompanion(liveText: Value('z' * (300 * 1024))),
        );
        final sweep = await store.sweepAfterCrash();
        expect(sweep.stopped, 2);
        final m = (await store.message(a))!;
        expect(m.message.state, AiMessageState.stopped);
        expect(m.message.liveText, 'short');
        expect(m.message.parts, [
          const ErrorPart(code: cutOffByCloseCode, kind: 'closed'),
        ]);
        final b = (await store.message(big))!;
        expect(b.liveTextTruncated, isTrue);
        expect(b.message.liveText!.length, lessThanOrEqualTo(256 * 1024));
      },
    );

    test('a second sweep changes nothing', () async {
      await addStreaming(store, chat, live: 'x');
      await store.sweepAfterCrash();
      final again = await store.sweepAfterCrash();
      expect((again.stopped, again.unknown), (0, 0));
    });
  });

  group('flattening', () {
    test('a flattened web search keeps its sources and count', () async {
      final u = await addUser(store, chat, 'q');
      final round = await toolRound(
        store,
        chat,
        callId: 'c-w',
        blob: '{"b":1}',
        install: 'plug',
      );
      const sources = WebSourcesPart(
        callId: 'c-w',
        provider: 'Tavily',
        sources: [WebSource(id: 'w1', title: 'A', url: 'https://a.example/')],
      );
      await store.transition(
        round.card,
        from: AiMessageState.allowed,
        to: AiMessageState.running,
      );
      await store.transition(
        round.card,
        from: AiMessageState.running,
        to: AiMessageState.done,
        parts: [
          call('c-w', 'web_search'),
          const SentPart(
            callId: 'c-w',
            state: SentState.finished,
            installId: 'web.tavily',
            source: 'Tavily',
            runs: [SentRun(script: webSearchScript)],
          ),
          sources,
        ],
      );

      expect(await store.flattenTurn(u), isTrue);

      final rows = await all();
      final parts = [for (final r in rows) ...r.message.parts];
      expect(parts.whereType<SentPart>(), isEmpty);
      expect(parts.whereType<WebSourcesPart>().single, sources);
      final usage = TurnItemUsage.fromParts(parts);
      expect(usage.webRuns, 1);
      expect(usage.sourceRuns, 0);
      expect(turnReadWeb(parts), isTrue);
      expect(turnReadSources(parts), isTrue);
      // The row that holds only the sources is not drawn.
      expect(
        chatItemsOf([for (final r in rows) r.message])
            .where((i) => i.message.role == AiMessageRole.tool),
        isEmpty,
      );
    });

    test('blob over 256 KiB flattens its turn at turn end', () async {
      final u = await addUser(store, chat);
      final round = await toolRound(
        store,
        chat,
        callId: 'c',
        blob: 'b' * (256 * 1024 + 1),
      );
      await finishCard(store, round.card, 'c');
      final end = await addStreaming(store, chat);
      await store.completeRound(
        messageId: end,
        finalParts: const [TextPart('final')],
      );

      expect(await store.endTurn(u), isTrue);
      final rows = await all();
      expect(
        [for (final m in rows) m.message.role],
        [AiMessageRole.user, AiMessageRole.assistant, AiMessageRole.assistant],
      );
      expect(rows[1].message.state, AiMessageState.error);
      expect(rows[1].message.parts, const [
        TextPart('t-c'),
        ErrorPart(code: 'too_large', kind: 'invalidResponse'),
      ]);
      expect(rows[2].message.parts, [const TextPart('final')]);
      expect(rows.every((m) => m.providerJson == null), isTrue);
    });

    test('calls-only oversized round keeps its too-large error row after flattening', () async {
      final u = await addUser(store, chat);
      final a = await addStreaming(store, chat);
      await store.completeRound(
        messageId: a,
        finalParts: [call('c1')],
        blob: 'b' * (256 * 1024 + 1),
        calls: [ToolCardDraft(call: call('c1'), needsConfirm: false)],
      );

      expect(await store.endTurn(u), isTrue);
      final rows = await all();
      expect(
        [for (final m in rows) m.message.role],
        [AiMessageRole.user, AiMessageRole.assistant],
      );
      expect(rows[1].message.state, AiMessageState.error);
      expect(rows[1].error, const AiStoredError.local('too_large'));
      expect(rows[1].providerJson, isNull);
      expect(rows[1].message.parts, const [
        ErrorPart(code: 'too_large', kind: 'invalidResponse'),
      ]);
    });

    test(
      'flattening keeps what the turn changed: item usage and done cards',
      () async {
        final u = await addUser(store, chat);
        final round = await toolRound(
          store,
          chat,
          callId: 'c',
          blob: '{"b":1}',
        );
        await store.transition(
          round.card,
          from: AiMessageState.allowed,
          to: AiMessageState.running,
        );
        await store.transition(
          round.card,
          from: AiMessageState.running,
          to: AiMessageState.done,
          parts: [
            call('c'),
            ToolResultPart(
              id: 'c',
              name: 'search_library',
              content: const [TextPart('ok')],
            ),
            DonePart(
              callId: 'c',
              removed: [
                for (var i = 0; i < 40; i++)
                  TrackRefSnapshot(trackId: i, title: 't$i'),
              ],
            ),
          ],
        );
        // The follow-up reply carries a blob over its cap so endTurn flattens
        // the turn.
        final reply = await addStreaming(store, chat);
        await store.completeRound(
          messageId: reply,
          finalParts: const [TextPart('done')],
          blob: 'b' * (256 * 1024 + 1),
        );

        Future<TurnItemUsage> usage() async => TurnItemUsage.fromParts([
          for (final m in await all()) ...m.message.parts,
        ]);
        expect((await usage()).removed, 40);

        // The turn ends (blob over its cap) and is flattened; a restart or a
        // reinstall flattens again. The retry of the turn still sees 40.
        expect(await store.endTurn(u), isTrue);
        expect(await store.clearProviderBlobs(installId: 'plug'), 0);
        final rows = await all();
        final card = rows.singleWhere(
          (m) => m.message.role == AiMessageRole.tool,
        );
        expect(card.message.parts.whereType<ToolCallPart>(), isEmpty);
        expect(card.message.parts.whereType<ToolResultPart>(), isEmpty);
        expect(card.message.parts.whereType<DonePart>(), hasLength(1));
        expect((await usage()).removed, 40);
        expect((await usage()).canRemove(11), isFalse);
        expect((await usage()).canRemove(10), isTrue);
      },
    );

    test(
      'flattening strips batch_halted and batch_stopped error parts',
      () async {
        final u = await addUser(store, chat);
        final a = await addStreaming(store, chat);
        final c1 = call('c1');
        final c2 = call('c2');
        final c3 = call('c3');
        final commit = await store.completeRound(
          messageId: a,
          finalParts: [const TextPart('x'), c1, c2, c3],
          blob: '{"b":1}',
          calls: [
            ToolCardDraft(call: c1, needsConfirm: false),
            ToolCardDraft(call: c2, needsConfirm: false),
            ToolCardDraft(call: c3, needsConfirm: false),
          ],
        );
        // c1: done + DonePart + batch_halted -> keeps DonePart only.
        await store.transition(
          commit.cardIds[0],
          from: AiMessageState.allowed,
          to: AiMessageState.running,
        );
        await store.transition(
          commit.cardIds[0],
          from: AiMessageState.running,
          to: AiMessageState.done,
          parts: [
            c1,
            ToolResultPart(
              id: 'c1',
              name: 'search_library',
              content: const [TextPart('ok')],
            ),
            const DonePart(
              callId: 'c1',
              added: [TrackRefSnapshot(trackId: 1, title: 't1')],
            ),
            const ErrorPart(code: batchHaltedCode, kind: 'halted'),
          ],
        );
        // c2: skipped + batch_stopped only -> nothing left -> deleted.
        await store.transition(
          commit.cardIds[1],
          from: AiMessageState.allowed,
          to: AiMessageState.skipped,
          parts: [
            c2,
            errorResult(c2, stoppedByUserText),
            const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
          ],
        );
        // c3: error + limit_reached -> limit_reached stays.
        await store.transition(
          commit.cardIds[2],
          from: AiMessageState.allowed,
          to: AiMessageState.running,
        );
        await store.transition(
          commit.cardIds[2],
          from: AiMessageState.running,
          to: AiMessageState.error,
          parts: [
            c3,
            errorResult(c3, 'limit'),
            const ErrorPart(code: limitReachedCode, kind: 'invalidResponse'),
          ],
        );

        expect(await store.flattenTurn(u), isTrue);
        final tools = (await all())
            .where((m) => m.message.role == AiMessageRole.tool)
            .toList();
        expect(tools.map((m) => m.message.id), [
          commit.cardIds[0],
          commit.cardIds[2],
        ]);
        expect(tools[0].message.parts.whereType<DonePart>(), hasLength(1));
        expect(tools[0].message.parts.whereType<ErrorPart>(), isEmpty);
        expect(
          tools[1].message.parts.whereType<ErrorPart>().single.code,
          limitReachedCode,
        );
      },
    );

    test('a normal turn is not flattened at turn end', () async {
      final u = await turnWithTools('a');
      expect(await store.endTurn(u), isFalse);
      expect(
        (await all()).any((m) => m.message.role == AiMessageRole.tool),
        isTrue,
      );
    });

    test(
      'conversation over 4 MiB of blobs flattens oldest turns atomically',
      () async {
        final turns = <int>[];
        // 17 turns of 250 KiB blobs: the last one pushes the total over 4 MiB.
        for (var i = 0; i < 17; i++) {
          turns.add(await turnWithTools('t$i', blob: 'x' * (250 * 1024)));
        }
        final rows = await all();
        bool flat(int turn) {
          final idx = rows.indexWhere((m) => m.message.id == turn);
          var j = idx + 1;
          while (j < rows.length &&
              rows[j].message.role != AiMessageRole.user) {
            final m = rows[j];
            if (m.message.role == AiMessageRole.tool ||
                m.message.parts.any((p) => p is ToolCallPart) ||
                m.providerJson != null) {
              return false;
            }
            j++;
          }
          return true;
        }

        expect(flat(turns.first), isTrue);
        expect(flat(turns.last), isFalse);
        // Only as many turns as needed: the second turn is still whole.
        expect(flat(turns[1]), isFalse);
        final bytes = rows.fold<int>(
          0,
          (s, m) => s + (m.providerJson?.length ?? 0),
        );
        expect(bytes, lessThanOrEqualTo(4 * 1024 * 1024));
        // The flattened turn keeps its text.
        expect(
          rows.any(
            (m) => m.message.parts.contains(const TextPart('answer-t0')),
          ),
          isTrue,
        );
      },
    );

    test('flattened turn keeps no tool call without its blob', () async {
      final u = await turnWithTools('a');
      await turnWithTools('b');
      expect(await store.flattenTurn(u), isTrue);
      final rows = await all();
      for (final m in rows) {
        if (m.message.role == AiMessageRole.assistant &&
            m.message.parts.any((p) => p is ToolCallPart)) {
          expect(m.providerJson, isNotNull, reason: 'call kept only with blob');
        }
      }
      // Turn a: text kept, calls, results and blobs gone.
      final a = rows
          .where((m) => m.message.role == AiMessageRole.assistant)
          .first;
      expect(a.message.parts, [const TextPart('t-c-a')]);
      expect(a.providerJson, isNull);
      // Turn b is untouched: its tool row is the only one left.
      expect(
        rows.where((m) => m.message.role == AiMessageRole.tool),
        hasLength(1),
      );
    });

    test('a running turn is not flattened', () async {
      final u = await addUser(store, chat);
      await toolRound(store, chat, callId: 'c', needsConfirm: true);
      expect(await store.flattenTurn(u), isFalse);
      expect(
        (await all()).any((m) => m.message.role == AiMessageRole.tool),
        isTrue,
      );
    });

    test('only a user message opens a turn', () async {
      final a = await addStreaming(store, chat);
      expect(await store.flattenTurn(a), isFalse);
      expect(await store.turnIdOf(a), isNull);
    });

    test('clearProviderBlobs drops a blob that belongs to no turn', () async {
      final a = await addStreaming(store, chat, install: 'old');
      await store.completeRound(
        messageId: a,
        finalParts: [const TextPart('hello')],
        blob: '{"b":1}',
        calls: const [],
      );
      expect(await store.clearProviderBlobs(installId: 'old'), 0);
      expect((await all()).single.providerJson, isNull);
    });

    test(
      'clearProviderBlobs flattens the turns of that install only',
      () async {
        await turnWithTools('a', install: 'old');
        await turnWithTools('b', install: 'other');
        expect(await store.clearProviderBlobs(installId: 'old'), 1);
        final rows = await all();
        expect(
          rows.where((m) => m.providerJson != null),
          hasLength(2),
          reason: 'the other install keeps its blobs',
        );
        expect(
          rows.where(
            (m) => m.message.installId == 'old' && m.providerJson != null,
          ),
          isEmpty,
        );
        expect(
          rows.where((m) => m.message.role == AiMessageRole.tool),
          hasLength(1),
        );
      },
    );

    test(
      'flattening deletes a tool row holding only a SentPart (no blank card)',
      () async {
        final u = await addUser(store, chat);
        final round = await toolRound(
          store,
          chat,
          callId: 'c-sent',
          blob: '{"b":1}',
        );
        await store.transition(
          round.card,
          from: AiMessageState.allowed,
          to: AiMessageState.running,
        );
        await store.transition(
          round.card,
          from: AiMessageState.running,
          to: AiMessageState.done,
          parts: [
            call('c-sent'),
            ToolResultPart(
              id: 'c-sent',
              name: 'search_source',
              content: const [TextPart('{"items":[]}')],
            ),
            const SentPart(
              callId: 'c-sent',
              state: SentState.finished,
              installId: 'src.yt',
              source: 'YouTube',
              hosts: ['youtube.com'],
              runs: [
                SentRun(
                  script: 'music.search',
                  fields: [SentField(label: 'query', value: 'hello')],
                ),
              ],
            ),
          ],
        );
        expect(await store.flattenTurn(u), isTrue);
        final rows = await all();
        expect(
          rows.where((m) => m.message.role == AiMessageRole.tool),
          isEmpty,
        );
        final userRow = rows.firstWhere((m) => m.message.id == u);
        expect(
          userRow.message.parts.whereType<SourceUsagePart>().single,
          const SourceUsagePart(sourceRuns: 1, runsByInstall: {'src.yt': 1}),
        );
        // Repeated flatten must not double count.
        expect(await store.flattenTurn(u), isTrue);
        final afterSecond = (await store.message(u))!.message;
        expect(
          afterSecond.parts.whereType<SourceUsagePart>().single,
          const SourceUsagePart(sourceRuns: 1, runsByInstall: {'src.yt': 1}),
        );
      },
    );

    test(
      'flattening folds aggregate source usage onto the turn user row without '
      'keeping discarded tool cards, and survives repeated flatten without '
      'double counting',
      () async {
        final u = await addUser(store, chat);
        final round = await toolRound(
          store,
          chat,
          callId: 'c-sent',
          blob: '{"b":1}',
        );
        await store.transition(
          round.card,
          from: AiMessageState.allowed,
          to: AiMessageState.running,
        );
        await store.transition(
          round.card,
          from: AiMessageState.running,
          to: AiMessageState.done,
          parts: [
            call('c-sent'),
            ToolResultPart(
              id: 'c-sent',
              name: 'search_source',
              content: const [TextPart('{"items":[]}')],
            ),
            const SentPart(
              callId: 'c-sent',
              state: SentState.finished,
              installId: 'src.yt',
              source: 'YouTube',
              hosts: ['youtube.com'],
              runs: [
                SentRun(
                  script: 'music.search',
                  fields: [SentField(label: 'query', value: 'secret-query')],
                ),
                SentRun(script: 'music.home'),
              ],
              rateLimited: true,
            ),
          ],
        );
        // Next round ended in error, so the turn is retryable.
        final errId = await addStreaming(store, chat);
        await store.transition(
          errId,
          from: AiMessageState.streaming,
          to: AiMessageState.error,
          parts: const [ErrorPart(code: 'server', kind: 'server')],
        );

        expect(await store.clearProviderBlobs(installId: 'plug'), 1);
        final rows = await all();
        expect(
          rows.where((m) => m.message.role == AiMessageRole.tool),
          isEmpty,
        );
        final userRow = rows.firstWhere((m) => m.message.id == u);
        expect(
          userRow.message.parts.whereType<SourceUsagePart>().single,
          const SourceUsagePart(
            sourceRuns: 2,
            runsByInstall: {'src.yt': 2},
            rateLimitedInstalls: {'src.yt'},
          ),
        );

        // Re-flattening keeps the same summary without double counting.
        expect(await store.flattenTurn(u), isTrue);
        final afterSecond = (await store.message(u))!.message;
        expect(
          afterSecond.parts.whereType<SourceUsagePart>().single,
          const SourceUsagePart(
            sourceRuns: 2,
            runsByInstall: {'src.yt': 2},
            rateLimitedInstalls: {'src.yt'},
          ),
        );
      },
    );

    test('flattening still drops provider blobs and keeps SentPart on tool rows '
        'when folding SourceUsagePart onto the user row would exceed partsJsonBytes '
        'or the user row is unreadable', () async {
      final small = ConversationStore(
        db,
        limits: const ConversationStoreLimits(partsJsonBytes: 512),
      );
      addTearDown(small.dispose);
      // User row fits under 512 bytes on its own, but leaves no room for SourceUsagePart.
      final u = await addUser(small, chat, 'u' * 450);
      final round = await toolRound(
        small,
        chat,
        callId: 'c-cap',
        blob: '{"b":1}',
      );
      await small.transition(
        round.card,
        from: AiMessageState.allowed,
        to: AiMessageState.running,
      );
      const sent = SentPart(
        callId: 'c-cap',
        state: SentState.finished,
        installId: 'src.yt',
        source: 'YouTube',
        runs: [
          SentRun(script: 'music.search'),
          SentRun(script: 'detail'),
        ],
        rateLimited: true,
      );
      await small.transition(
        round.card,
        from: AiMessageState.running,
        to: AiMessageState.done,
        parts: [
          call('c-cap'),
          ToolResultPart(
            id: 'c-cap',
            name: 'search_source',
            content: const [TextPart('{"items":[]}')],
          ),
          sent,
        ],
      );

      // Does not throw; flattens the turn (drops blobs and tool call/result),
      // skips folding onto the user row, and keeps SentPart on the tool row.
      expect(await small.flattenTurn(u), isTrue);

      final userAfter = (await small.message(u))!.message;
      expect(userAfter.parts.whereType<SourceUsagePart>(), isEmpty);
      final cardAfter = (await small.message(round.card))!.message;
      expect(cardAfter.parts, [sent]);
      final assistantAfter = (await small.message(round.assistant))!;
      expect(assistantAfter.providerJson, isNull);
      expect(assistantAfter.message.parts.whereType<ToolCallPart>(), isEmpty);

      // Usage is preserved via the kept SentPart, even across repeated flatten.
      expect(await small.flattenTurn(u), isTrue);
      final turnRows = await small.latestTurn(chat);
      final usage = TurnItemUsage.fromParts([
        for (final r in turnRows) ...r.message.parts,
      ]);
      expect(usage.sourceRuns, 2);
      expect(usage.runsForSource('src.yt'), 2);
      expect(usage.isSourceRateLimited('src.yt'), isTrue);

      // Unreadable user row with source usage also flattens blobs while keeping SentPart.
      final u2 = await addUser(small, chat, 'ok');
      final round2 = await toolRound(
        small,
        chat,
        callId: 'c-corrupt',
        blob: '{"b":2}',
      );
      await small.transition(
        round2.card,
        from: AiMessageState.allowed,
        to: AiMessageState.running,
      );
      const sent2 = SentPart(
        callId: 'c-corrupt',
        state: SentState.finished,
        installId: 'src.sc',
        runs: [SentRun(script: 'music.search')],
      );
      await small.transition(
        round2.card,
        from: AiMessageState.running,
        to: AiMessageState.done,
        parts: [
          call('c-corrupt'),
          ToolResultPart(
            id: 'c-corrupt',
            name: 'search_source',
            content: const [TextPart('{"items":[]}')],
          ),
          sent2,
        ],
      );
      await (db.update(db.aiMessages)..where((m) => m.id.equals(u2))).write(
        const AiMessagesCompanion(partsJson: Value('{corrupt')),
      );

      expect(await small.flattenTurn(u2), isTrue);
      expect((await small.message(round2.assistant))!.providerJson, isNull);
      final card2 = (await small.message(round2.card))!.message;
      expect(card2.parts, [sent2]);
      final usage2 = TurnItemUsage.fromParts(card2.parts);
      expect(usage2.sourceRuns, 1);
      expect(usage2.runsForSource('src.sc'), 1);
    });
  });

  group('putRunningPart', () {
    const start1 = SentPart(
      callId: 'c1',
      state: SentState.started,
      installId: 'src.yt',
      source: 'YouTube',
      runs: [
        SentRun(
          script: 'music.search',
          fields: [SentField(label: 'query', value: 'one')],
        ),
      ],
    );
    const start2 = SentPart(
      callId: 'c1',
      state: SentState.started,
      installId: 'src.yt',
      source: 'YouTube',
      runs: [
        SentRun(
          script: 'music.search',
          fields: [SentField(label: 'query', value: 'one')],
        ),
        SentRun(script: 'music.home'),
      ],
    );

    test('writes only while running, replaces prior SentPart for same callId, and survives heal to unknown', () async {
      final round = await toolRound(store, chat, callId: 'c1');
      // Allowed: refused, writes nothing.
      expect(await store.putRunningPart(round.card, start1), isFalse);
      expect(
        (await store.message(round.card))!.message.parts.whereType<SentPart>(),
        isEmpty,
      );

      await store.transition(
        round.card,
        from: AiMessageState.allowed,
        to: AiMessageState.running,
      );
      expect(await store.putRunningPart(round.card, start1), isTrue);
      expect(
        (await store.message(round.card))!.message.parts.whereType<SentPart>(),
        [start1],
      );

      // Second put replaces the first SentPart instead of duplicating it.
      expect(await store.putRunningPart(round.card, start2), isTrue);
      expect(
        (await store.message(round.card))!.message.parts.whereType<SentPart>(),
        [start2],
      );

      // Healing running -> unknown (crash/restart) keeps the start record.
      await store.transition(
        round.card,
        from: AiMessageState.running,
        to: AiMessageState.unknown,
      );
      final healed = (await store.message(round.card))!;
      expect(healed.message.state, AiMessageState.unknown);
      expect(healed.message.parts.whereType<SentPart>(), [start2]);

      // Once unknown (not running), putRunningPart refuses and never resurrects.
      expect(await store.putRunningPart(round.card, start1), isFalse);
      final after = (await store.message(round.card))!;
      expect(after.message.state, AiMessageState.unknown);
      expect(after.message.parts.whereType<SentPart>(), [start2]);
    });

    test('refuses pending, done, error, and skipped rows', () async {
      final pending = await toolRound(
        store,
        chat,
        callId: 'cp',
        needsConfirm: true,
      );
      expect(await store.putRunningPart(pending.card, start1), isFalse);

      final done = await toolRound(store, chat, callId: 'cd');
      await finishCard(store, done.card, 'cd');
      expect(await store.putRunningPart(done.card, start1), isFalse);
      expect(
        (await store.message(done.card))!.message.state,
        AiMessageState.done,
      );

      final skipped = await toolRound(store, chat, callId: 'cs');
      await store.transition(
        skipped.card,
        from: AiMessageState.allowed,
        to: AiMessageState.skipped,
      );
      expect(await store.putRunningPart(skipped.card, start1), isFalse);
    });

    test('sweepAfterCrash keeps start record on unknown row', () async {
      final round = await toolRound(store, chat, callId: 'c1');
      await store.transition(
        round.card,
        from: AiMessageState.allowed,
        to: AiMessageState.running,
      );
      expect(await store.putRunningPart(round.card, start1), isTrue);

      final sweep = await store.sweepAfterCrash();
      expect(sweep.unknown, 1);
      final after = (await store.message(round.card))!;
      expect(after.message.state, AiMessageState.unknown);
      expect(after.message.parts.whereType<SentPart>(), [start1]);
    });

    test('part over row cap throws AiStoreTooLarge without mutating the running row', () async {
      final small = ConversationStore(
        db,
        limits: const ConversationStoreLimits(partsJsonBytes: 512),
      );
      addTearDown(small.dispose);
      final round = await toolRound(small, chat, callId: 'cb');
      await small.transition(
        round.card,
        from: AiMessageState.allowed,
        to: AiMessageState.running,
      );
      final huge = SentPart(
        callId: 'cb',
        state: SentState.started,
        installId: 'src.yt',
        runs: [
          SentRun(
            script: 'music.search',
            fields: [SentField(label: 'query', value: 'x' * 600)],
          ),
        ],
      );
      await expectLater(
        () => small.putRunningPart(round.card, huge),
        throwsA(isA<AiStoreTooLarge>()),
      );
      final after = (await small.message(round.card))!;
      expect(after.message.state, AiMessageState.running);
      expect(after.error, isNull);
      expect(after.message.parts.whereType<SentPart>(), isEmpty);
    });
  });
}
