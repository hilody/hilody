import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/driver_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/loop/may_execute.dart';
import 'package:hilody/src/ai/domain/output/chat_readiness.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/state/ai_settings_providers.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart' show TrackRow;
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_flush.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_send.dart';
import 'package:hilody/src/ai/state/chat_view/composer_view.dart';
import 'package:hilody/src/library/domain/ask_ai_target.dart';
import 'package:hilody/src/library/state/play/play_requests.dart';
import 'package:hilody/src/plugins/data/install/remover.dart';

import '../../support/async_settle.dart';
import '../data/conversation_store_fixtures.dart';
import '../domain/tools/fake_tool_env.dart';
import 'chat_harness.dart';

/// A read tool that waits for the test.
class GateTool extends AiTool {
  GateTool();

  final gate = Completer<void>();
  final started = Completer<void>();

  @override
  String get name => 'gate_tool';
  @override
  String get description => 'Waits.';
  @override
  AiToolGroup get group => AiToolGroup.librarySearch;
  @override
  Map<String, Object?> get parameters => {
    'type': 'object',
    'properties': <String, Object?>{},
  };

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, env) async {
    started.complete();
    await gate.future;
    return const ToolOutcome.ok('done');
  }
}

/// A read tool whose result says it replaced the queue 1, 2, 3 (playing 2).
class SwapQueueTool extends AiTool {
  const SwapQueueTool({this.tracks = const [1, 2, 3], this.playing = 1});

  final List<int> tracks;
  final int playing;

  @override
  String get name => 'swap_queue';
  @override
  String get description => 'Swaps.';
  @override
  AiToolGroup get group => AiToolGroup.librarySearch;
  @override
  Map<String, Object?> get parameters => {
    'type': 'object',
    'properties': <String, Object?>{},
  };

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, env) async =>
      ToolOutcome.ok(
        'ok',
        done: ToolDone(
          replacedQueue: ReplacedQueueSnapshot(
            tracks: tracks,
            userOrder: tracks,
            shuffled: false,
            previousIndex: playing,
          ),
        ),
      );
}

class _ProbeTool extends AiTool {
  _ProbeTool(this.name, {this.risk = ToolRisk.read});

  @override
  final String name;
  @override
  final ToolRisk risk;
  int runs = 0;

  @override
  String get description => 'probe $name';
  @override
  AiToolGroup get group => risk == ToolRisk.write
      ? AiToolGroup.queueEdit
      : AiToolGroup.librarySearch;
  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': <String, Object?>{},
  };

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, env) async {
    runs++;
    return const ToolOutcome.ok('{"ok":true}');
  }
}

class _FlakySkipConversationStore extends ConversationStore {
  _FlakySkipConversationStore(
    super.db, {
    required this.failSkipAt,
    this.failLatestTurn = false,
  });

  final int failSkipAt;
  bool failLatestTurn;
  bool healthy = false;
  bool failDelete = false;
  bool failDeleteAll = false;
  bool failAppendUser = false;
  Completer<void>? holdAppendUser;
  Completer<void>? reachedAppendUser;
  Completer<void>? holdClose;
  Completer<void>? reachedClose;
  int skipsSeen = 0;
  int? pauseTransitionMessageId;
  Completer<void>? transitionPaused;
  Completer<void>? resumeTransition;

  @override
  Future<void> delete(int id) {
    if (failDelete) throw StateError('injected session delete failure');
    return super.delete(id);
  }

  @override
  Future<void> deleteAll() {
    if (failDeleteAll) throw StateError('injected session deleteAll failure');
    return super.deleteAll();
  }

  @override
  Future<List<StoredMessage>> latestTurn(int conversationId) {
    if (!healthy && failLatestTurn) {
      throw StateError('injected session snapshot failure');
    }
    return super.latestTurn(conversationId);
  }

  @override
  Future<int?> closeOpenCards(
    int conversationId, {
    required List<AiPart>? Function(AiMessage card) skipParts,
    List<AiPart>? appendUser,
  }) async {
    if (appendUser != null) {
      final hold = holdAppendUser;
      if (hold != null) {
        holdAppendUser = null;
        reachedAppendUser?.complete();
        await hold.future;
      }
      if (failAppendUser) {
        throw StateError('injected session appendUser failure');
      }
    } else {
      final hold = holdClose;
      if (hold != null) {
        holdClose = null;
        reachedClose?.complete();
        await hold.future;
      }
    }
    var txSkips = 0;
    return super.closeOpenCards(
      conversationId,
      skipParts: (card) {
        if (!healthy) {
          final index = txSkips++;
          skipsSeen++;
          if (index >= failSkipAt) {
            throw StateError('injected session close failure #$index');
          }
        }
        return skipParts(card);
      },
      appendUser: appendUser,
    );
  }

  @override
  Future<bool> transition(
    int messageId, {
    required AiMessageState from,
    required AiMessageState to,
    List<AiPart>? parts,
    AiStoredError? error,
  }) async {
    if (pauseTransitionMessageId == messageId && to == AiMessageState.skipped) {
      pauseTransitionMessageId = null;
      transitionPaused?.complete();
      await resumeTransition?.future;
    }
    if (!healthy && to == AiMessageState.skipped) {
      final index = skipsSeen++;
      if (index >= failSkipAt) {
        throw StateError('injected session skip failure #$index');
      }
    }
    return super.transition(
      messageId,
      from: from,
      to: to,
      parts: parts,
      error: error,
    );
  }
}

class _NoTitleStore extends ConversationStore {
  _NoTitleStore(super.db);

  @override
  Future<bool> setAutoTitle(int id, String title) async =>
      throw StateError('no title');
}

void main() {
  late ChatHarness t;
  late GateTool gateTool;

  Future<void> start({
    bool ready = true,
    FakeLibrary? library,
    SwapQueueTool swap = const SwapQueueTool(),
  }) async {
    gateTool = GateTool();
    t = await ChatHarness.create(
      ready: ready,
      tools: [gateTool, swap],
      library: library,
    );
  }

  tearDown(() async => t.dispose());

  int openId() => t.session.state.conversationId!;
  Future<List<AiMessage>> transcript() async => [
    for (final m in await t.store.messages(openId(), limit: 100)) m.message,
  ];
  ToolCallPart? callOf(AiMessage m) =>
      m.parts.whereType<ToolCallPart>().firstOrNull;

  test('send streams the reply and persists the turn', () async {
    await start();
    t.engine.rounds.add(
      ScriptedRound.reply('Hello there', chunks: ['Hello', ' there']),
    );
    final live = <String>[];
    final sub = t.session.liveText.listen((e) => live.add(e.text));

    final sent = await t.sendAndWait('hi');
    await sub.cancel();

    expect(sent.userMessageId, isNotNull);
    expect(live, ['Hello', 'Hello there']);
    final rows = await transcript();
    expect(rows.map((m) => (m.role, m.state)), [
      (AiMessageRole.user, AiMessageState.complete),
      (AiMessageRole.assistant, AiMessageState.complete),
    ]);
    expect(rows.last.parts, [const TextPart('Hello there')]);
    expect(rows.last.model, 'gemini-2.5-flash');
    expect(t.session.state.turnState, TurnState.idle);
    final input = t.engine.inputs.single;
    expect(input['model'], 'gemini-2.5-flash');
    expect(jsonEncode(input['messages']), contains('hi'));
    expect((await t.store.conversation(openId()))!.title, 'hi');
  });

  test('send with missing data returns missingData and keeps chips', () async {
    await start();
    const chip = ChipPart(kind: ChipKind.playlist, ref: 'gone', label: 'Old');
    t.container.read(chatAttachmentsProvider.notifier).attach(chip);

    final result = await t.session.send('what is in it?');

    expect(result, isA<SendMissingData>());
    final issue = (result as SendMissingData).issues.single;
    expect(issue, isA<ChipUnavailable>());
    expect(t.container.read(chatAttachmentsProvider).attached, [chip]);
    expect(t.engine.streamRequests, isEmpty);
    expect(await t.store.latestSeq(openId()), 0);
  });

  test('an accepted send clears the attached chips', () async {
    await start();
    final attachments = t.container.read(chatAttachmentsProvider.notifier);
    attachments.attachTarget(
      const AskAiTarget.songs([AskAiTrack(id: 7, title: 'Song')]),
    );
    await t.sendAndWait('tell me');
    expect(t.container.read(chatAttachmentsProvider).attached, isEmpty);
    final user = (await transcript()).first;
    expect(user.parts.whereType<ChipPart>().single.kind, ChipKind.songs);
    expect(user.parts.whereType<DataPart>(), isNotEmpty);
  });

  test('a failed title write still counts the message as sent', () async {
    t = await ChatHarness.create(makeStore: _NoTitleStore.new);
    final attachments = t.container.read(chatAttachmentsProvider.notifier);
    attachments.attachTarget(
      const AskAiTarget.songs([AskAiTrack(id: 7, title: 'Song')]),
    );

    final sent = await t.sendAndWait('tell me');

    expect(sent.userMessageId, isNotNull);
    expect(t.container.read(chatAttachmentsProvider).attached, isEmpty);
    final users = (await transcript()).where(
      (m) => m.role == AiMessageRole.user,
    );
    expect(users, hasLength(1));
  });

  test('send is blocked while the plugin has no key', () async {
    await start(ready: false);
    final result = await t.session.send('hi');
    expect(result, isA<SendBlocked>());
    expect((result as SendBlocked).readiness, isA<ChatNeedsKey>());
    expect(t.engine.streamRequests, isEmpty);
  });

  test('stop keeps the partial text', () async {
    await start();
    t.engine.rounds.add(
      const ScriptedRound(
        events: ['{"t":"text","d":"Par"}'],
        untilCancelled: true,
      ),
    );
    final live = <String>[];
    t.session.liveText.listen((e) => live.add(e.text));
    final sent = await t.session.send('go') as SendSent;
    await until(() => live.isNotEmpty);

    await t.session.stop();
    await sent.done;

    final assistant = (await transcript()).last;
    expect(assistant.state, AiMessageState.stopped);
    expect(assistant.liveText, 'Par');
    expect(t.session.state.turnState, TurnState.idle);
  });

  test('opening another conversation stops the turn', () async {
    await start();
    t.engine.rounds.add(const ScriptedRound(untilCancelled: true));
    await t.session.send('go');
    final first = openId();
    await until(() => t.engine.streamRequests.isNotEmpty);
    final other = await t.store.create(
      title: 'o',
      permission: AiPermission.ask,
    );

    expect(await t.session.open(other.id), isTrue);

    expect(openId(), other.id);
    expect(t.engine.cancelled, isNotEmpty);
    final rows = await t.store.messages(first, limit: 10);
    expect(rows.last.message.state, AiMessageState.stopped);
  });

  test('a new launch reopens the empty conversation, not another', () async {
    await start();
    final first = await t.session.newConversation();
    t.container.invalidate(chatSessionProvider); // nothing open after a launch
    expect(t.session.state.conversationId, isNull);

    expect(await t.session.newConversation(), first);
    expect(await t.store.latestSeq(first), 0);
    expect(await t.h.db.select(t.h.db.aiConversations).get(), hasLength(1));
  });

  test('a reused empty chat takes the current default permission', () async {
    await start();
    final first = await t.session.newConversation();
    expect((await t.store.conversation(first))!.permission, AiPermission.ask);
    t.container.invalidate(chatSessionProvider);
    await t.container
        .read(aiDefaultPermissionProvider.notifier)
        .set(AiPermission.readOnly);

    expect(await t.session.newConversation(), first);
    expect(
      (await t.store.conversation(first))!.permission,
      AiPermission.readOnly,
    );
  });

  test('a reused empty chat is rebound when its plugin is gone', () async {
    await start();
    final first = await t.session.newConversation();
    expect((await t.store.conversation(first))!.installId, t.installId);
    expect(await t.h.actions.remover.remove(t.installId), RemoveResult.removed);
    t.container.invalidate(chatSessionProvider);

    expect(await t.session.newConversation(), first);
    final chat = (await t.store.conversation(first))!;
    expect(chat.installId, isNull);
    expect(chat.model, isNull);
  });

  test('a launch after a used chat opens one new empty chat', () async {
    await start();
    final used = await t.session.newConversation();
    await addUser(t.store, used);
    t.container.invalidate(chatSessionProvider);

    final next = await t.session.newConversation();
    expect(next, isNot(used));
    t.container.invalidate(chatSessionProvider);
    expect(await t.session.newConversation(), next);
    expect([for (final c in await t.store.list()) c.id], [used]);
  });

  test('open refuses a conversation that does not exist', () async {
    await start();
    await t.session.newConversation();
    expect(await t.session.open(9999), isFalse);
  });

  test('delete during a stream stops, then deletes', () async {
    await start();
    t.engine.rounds.add(const ScriptedRound(untilCancelled: true));
    await t.session.send('go');
    final id = openId();
    await until(() => t.engine.streamRequests.isNotEmpty);

    await t.session.delete(id);

    expect(await t.store.conversation(id), isNull);
    expect(t.engine.cancelled, isNotEmpty);
  });

  test('delete during a running tool waits, then deletes', () async {
    await start();
    t.engine.rounds.add(
      ScriptedRound.calls([
        {'name': 'gate_tool', 'args': <String, Object?>{}},
      ]),
    );
    await t.session.send('go');
    final id = openId();
    await gateTool.started.future;

    var deleted = false;
    final deleting = t.session.delete(id).then((_) => deleted = true);
    // reuse-ok: test-real-sleep: negative-wait: the delete must stay pending while the tool runs; a wrong early delete needs time to land
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(deleted, isFalse, reason: 'the tool is still running');
    expect(await t.store.conversation(id), isNotNull);

    gateTool.gate.complete();
    await deleting;
    expect(await t.store.conversation(id), isNull);
  });

  test('deleting the open conversation opens a new empty one', () async {
    await start();
    await t.sendAndWait('hi');
    final id = openId();

    await t.session.delete(id);

    expect(openId(), isNot(id));
    expect(await t.store.latestSeq(openId()), 0);
    expect(t.session.state.turnState, TurnState.idle);
  });

  test('deleteAll with an active turn clears the chat plugin logs', () async {
    await start();
    t.engine.rounds.add(const ScriptedRound(untilCancelled: true));
    await t.session.send('go');
    await until(() => t.engine.streamRequests.isNotEmpty);

    await t.session.deleteAll();

    expect(t.logs.cleared, [t.installId]);
    expect(await t.store.list(), isEmpty, reason: 'no history is left');
    final all = await t.h.db.select(t.h.db.aiConversations).get();
    expect(all, hasLength(1), reason: 'only the new empty chat is left');
    expect(await t.store.latestSeq(all.single.id), 0);
  });

  test('flushChat writes the live text', () async {
    await start();
    t.engine.rounds.add(
      const ScriptedRound(
        events: ['{"t":"text","d":"abc"}'],
        untilCancelled: true,
      ),
    );
    final live = <String>[];
    t.session.liveText.listen((e) => live.add(e.text));
    await t.session.send('go');
    await until(() => live.isNotEmpty);
    t.engine.lastOnEvent!('{"t":"text","d":"def"}');
    await until(() => live.length == 2);

    await flushChat(t.container);

    expect((await transcript()).last.liveText, 'abcdef');
  });

  test(
    'the first streamed text is written without waiting for a flush',
    () async {
      await start();
      t.engine.rounds.add(
        const ScriptedRound(
          events: ['{"t":"text","d":"abc"}'],
          untilCancelled: true,
        ),
      );
      final live = <String>[];
      t.session.liveText.listen((e) => live.add(e.text));
      await t.session.send('go');
      await until(() => live.isNotEmpty);

      // No flushChat and no interval elapsed: a kill now still keeps it.
      final swept = await t.store.sweepAfterCrash();

      expect(swept.stopped, 1);
      expect((await transcript()).last.liveText, 'abc');
    },
  );

  test('later text is written once per interval, not per delta', () async {
    await start();
    t.engine.rounds.add(
      const ScriptedRound(
        events: ['{"t":"text","d":"abc"}'],
        untilCancelled: true,
      ),
    );
    final live = <String>[];
    t.session.liveText.listen((e) => live.add(e.text));
    await t.session.send('go');
    await until(() => live.isNotEmpty);
    Future<String?> stored() async => (await transcript()).last.liveText;
    await until(() async => await stored() == 'abc');

    // Inside the interval: shown live, not written.
    t.engine.lastOnEvent!('{"t":"text","d":"def"}');
    await until(() => live.length == 2);
    // reuse-ok: test-real-sleep: negative-wait: a write inside the flush interval would need time to land
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(await stored(), 'abc');

    // After the interval the next delta writes everything received so far.
    // reuse-ok: test-real-sleep: negative-past-interval: outlasts liveFlushInterval (1 s, loop_driver.dart); the next delta must write again
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    t.engine.lastOnEvent!('{"t":"text","d":"ghi"}');
    await until(() async => await stored() == 'abcdefghi');
  });

  test('kill after some deltas keeps the flushed prefix', () async {
    await start();
    t.engine.rounds.add(
      const ScriptedRound(
        events: ['{"t":"text","d":"abc"}'],
        untilCancelled: true,
      ),
    );
    final live = <String>[];
    t.session.liveText.listen((e) => live.add(e.text));
    await t.session.send('go');
    await until(() => live.isNotEmpty);
    await flushChat(t.container);
    // More text arrives that no flush wrote before the process dies.
    t.engine.lastOnEvent!('{"t":"text","d":"def"}');
    await until(() => live.length == 2);

    final swept = await t.store.sweepAfterCrash();

    expect(swept.stopped, 1);
    final assistant = (await transcript()).last;
    expect(assistant.state, AiMessageState.stopped);
    expect(assistant.liveText, 'abc');
  });

  test('disposing the container mid-run cancels the runner', () async {
    await start();
    t.engine.rounds.add(const ScriptedRound(untilCancelled: true));
    await t.session.send('go');
    await until(() => t.engine.streamRequests.isNotEmpty);

    t.disposeContainer();

    await until(() => t.engine.cancelled.isNotEmpty);
  });

  test('removing a plugin clears its provider blobs', () async {
    await start();
    final chat = await t.session.newConversation();
    await addUser(t.store, chat);
    final round = await toolRound(
      t.store,
      chat,
      callId: 't1-r1-0',
      install: t.installId,
    );
    await finishCard(t.store, round.card, 't1-r1-0');
    expect(
      (await t.store.messages(chat)).any((m) => m.providerJson != null),
      isTrue,
    );

    expect(await t.h.actions.remover.remove(t.installId), RemoveResult.removed);

    await until(() async {
      final rows = await t.store.messages(chat, limit: 100);
      return rows.every((m) => m.providerJson == null);
    });
  });

  test(
    'startup recovery skips unstarted allowed cards of latest turn as '
    'interrupted once per conversation and leaves pending cards alone',
    () async {
      await start();
      // Seed an unopened conversation (as if committed right before app close)
      // with two allowed calls that never started.
      final conv = await t.store.create(
        title: 'Interrupted',
        permission: AiPermission.auto,
        installId: t.installId,
        installGeneration: (await t.h.rows.liveById(t.installId))!.installedAt,
        model: 'gpt-test',
      );
      await addUser(t.store, conv.id, 'go');
      final a = await addStreaming(t.store, conv.id, install: t.installId);
      final c1 = call('t1-r1-0');
      final c2 = call('t1-r1-1');
      await t.store.completeRound(
        messageId: a,
        finalParts: [const TextPart('x'), c1, c2],
        blob: '{"b":1}',
        calls: [
          ToolCardDraft(call: c1, needsConfirm: false),
          ToolCardDraft(call: c2, needsConfirm: false),
        ],
      );

      // Opening the conversation in this run runs D5 recovery before any armed
      // action: both allowed cards become skipped(interrupted), nothing runs.
      expect(await t.session.open(conv.id), isTrue);
      final afterOpen = (await transcript())
          .where((m) => m.role == AiMessageRole.tool)
          .toList();
      expect(afterOpen.map((m) => m.state), [
        AiMessageState.skipped,
        AiMessageState.skipped,
      ]);
      expect(resultTextOf(afterOpen[0]), interruptedSkippedText);
      expect(resultTextOf(afterOpen[1]), interruptedSkippedText);
      expect(t.engine.streamRequests, isEmpty);

      // Retry now asks the model again with what happened.
      t.engine.rounds.add(ScriptedRound.reply('recovered'));
      final started = await t.session.retry();
      await (started as DriverStarted).done;
      expect(t.engine.streamRequests, hasLength(1));

      // A second conversation with a pending card keeps it pending on open.
      final pendingConv = await t.store.create(
        title: 'Pending',
        permission: AiPermission.ask,
        installId: t.installId,
        installGeneration: (await t.h.rows.liveById(t.installId))!.installedAt,
        model: 'gpt-test',
      );
      await addUser(t.store, pendingConv.id, 'go');
      final pa = await addStreaming(
        t.store,
        pendingConv.id,
        install: t.installId,
      );
      final pc = call('t2-r1-0');
      await t.store.completeRound(
        messageId: pa,
        finalParts: [const TextPart('x'), pc],
        blob: '{"b":1}',
        calls: [ToolCardDraft(call: pc, needsConfirm: true)],
      );

      expect(await t.session.open(pendingConv.id), isTrue);
      final pendingRows = (await transcript())
          .where((m) => m.role == AiMessageRole.tool)
          .toList();
      expect(pendingRows.single.state, AiMessageState.pending);

      // Re-opening an already-recovered conversation in the same app run does
      // not skip allowed cards again (once per app run per conversation).
      await addUser(t.store, conv.id, 'second');
      final a2 = await addStreaming(t.store, conv.id, install: t.installId);
      final c3 = call('t3-r1-0');
      await t.store.completeRound(
        messageId: a2,
        finalParts: [const TextPart('y'), c3],
        blob: '{"b":2}',
        calls: [ToolCardDraft(call: c3, needsConfirm: false)],
      );
      expect(await t.session.open(conv.id), isTrue);
      final afterReopen = (await transcript())
          .where((m) => m.role == AiMessageRole.tool)
          .last;
      expect(afterReopen.state, AiMessageState.allowed);
    },
  );

  for (final failSkipAt in [0, 1]) {
    test('session open fail-closed on skip #$failSkipAt keeps recovery pending '
        'for Retry and Allow without switching conversations', () async {
      late _FlakySkipConversationStore flakyStore;
      final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
      t = await ChatHarness.create(
        tools: [writeProbe],
        makeStore: (db) => flakyStore = _FlakySkipConversationStore(
          db,
          failSkipAt: failSkipAt,
        ),
      );
      final gen = (await t.h.rows.liveById(t.installId))!.installedAt;

      // Auto conversation with 2 unstarted allowed calls.
      final autoConv = await t.store.create(
        title: 'Auto fail',
        permission: AiPermission.auto,
        installId: t.installId,
        installGeneration: gen,
        model: 'gemini-2.5-flash',
      );
      await addUser(t.store, autoConv.id, 'go');
      final a1 = await addStreaming(t.store, autoConv.id, install: t.installId);
      final ac1 = ToolCallPart.parsed(
        id: 't1-r1-0',
        name: 'write_probe',
        args: const {},
      );
      final ac2 = ToolCallPart.parsed(
        id: 't1-r1-1',
        name: 'write_probe',
        args: const {},
      );
      await t.store.completeRound(
        messageId: a1,
        finalParts: [const TextPart('x'), ac1, ac2],
        blob: '{"b":1}',
        calls: [
          ToolCardDraft(call: ac1, needsConfirm: false),
          ToolCardDraft(call: ac2, needsConfirm: false),
        ],
      );

      expect(await t.session.open(autoConv.id), isTrue);
      expect(t.session.state.turnState, TurnState.error);
      expect(t.session.state.lastView, internalErrorView);

      // Retry once healthy without switching conversations: 0 old runs, 1 model call.
      flakyStore.healthy = true;
      t.engine.rounds.add(ScriptedRound.reply('recovered'));
      await ((await t.session.retry()) as DriverStarted).done;
      expect(writeProbe.runs, 0);
      expect(t.engine.streamRequests, hasLength(1));

      // Mixed [allowed, pending] conversation failing at open -> Allow once healthy.
      flakyStore
        ..healthy = false
        ..skipsSeen = 0;
      final mixedConv = await t.store.create(
        title: 'Mixed fail',
        permission: AiPermission.ask,
        installId: t.installId,
        installGeneration: gen,
        model: 'gemini-2.5-flash',
      );
      await addUser(t.store, mixedConv.id, 'go');
      final a2 = await addStreaming(
        t.store,
        mixedConv.id,
        install: t.installId,
      );
      final mc1 = ToolCallPart.parsed(
        id: 't2-r1-0',
        name: 'write_probe',
        args: const {},
      );
      final mc2 = ToolCallPart.parsed(
        id: 't2-r1-1',
        name: 'write_probe',
        args: const {},
      );
      final committed = await t.store.completeRound(
        messageId: a2,
        finalParts: [const TextPart('x'), mc1, mc2],
        blob: '{"b":1}',
        calls: [
          ToolCardDraft(call: mc1, needsConfirm: true),
          ToolCardDraft(call: mc2, needsConfirm: true),
        ],
      );
      await t.store.resolveConfirm(
        committed.cardIds[0],
        ConfirmStatus.allowed,
        approvalHash: callHash(mc1),
      );

      expect(await t.session.open(mixedConv.id), isTrue);
      expect(t.session.state.turnState, TurnState.error);
      expect(t.session.state.lastView, internalErrorView);

      flakyStore.healthy = true;
      expect(await t.session.allow(mc2.id), CardAnswer.notPending);
      expect(writeProbe.runs, 0);
      expect(t.engine.streamRequests, hasLength(1));
      final mixedRows = (await transcript())
          .where((m) => m.role == AiMessageRole.tool)
          .toList();
      expect(mixedRows.map((m) => m.state), [
        AiMessageState.skipped,
        AiMessageState.skipped,
      ]);
      expect(resultTextOf(mixedRows[0]), interruptedSkippedText);
      expect(resultTextOf(mixedRows[1]), interruptedSkippedText);
    });
  }

  test(
    'R2 permission cleanup waits behind pending recovery: switch to read-only '
    '(where denying A would commit and B would fail) persists permission at '
    'once without touching cards, and switch back + Allow B closes B '
    'interrupted with zero runs',
    () async {
      late _FlakySkipConversationStore flakyStore;
      final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
      t = await ChatHarness.create(
        tools: [writeProbe],
        makeStore: (db) =>
            flakyStore = _FlakySkipConversationStore(db, failSkipAt: 1),
      );
      final gen = (await t.h.rows.liveById(t.installId))!.installedAt;

      final conv = await t.store.create(
        title: 'R2 mixed',
        permission: AiPermission.ask,
        installId: t.installId,
        installGeneration: gen,
        model: 'gemini-2.5-flash',
      );
      await addUser(t.store, conv.id, 'go');
      final a = await addStreaming(t.store, conv.id, install: t.installId);
      final cA = ToolCallPart.parsed(
        id: 't1-r1-0',
        name: 'write_probe',
        args: const {},
      );
      final cB = ToolCallPart.parsed(
        id: 't1-r1-1',
        name: 'write_probe',
        args: const {},
      );
      final committed = await t.store.completeRound(
        messageId: a,
        finalParts: [const TextPart('x'), cA, cB],
        blob: '{"b":1}',
        calls: [
          ToolCardDraft(call: cA, needsConfirm: true),
          ToolCardDraft(call: cB, needsConfirm: true),
        ],
      );
      await t.store.resolveConfirm(
        committed.cardIds[0],
        ConfirmStatus.allowed,
        approvalHash: callHash(cA),
      );

      // Recovery fails on open (closeOpenCards rolls back A when B throws).
      expect(await t.session.open(conv.id), isTrue);
      expect(t.session.state.turnState, TurnState.error);
      expect(t.session.state.lastView, internalErrorView);

      // Reset skipsSeen so a direct denyOpenWrites call would commit A (index
      // 0) and fail on B (index 1) — Codex R2's exact sequence.
      flakyStore.skipsSeen = 0;
      await t.session.setPermission(AiPermission.readOnly);

      // Permission is persisted immediately so execution checks stay effective.
      expect(
        (await t.store.conversation(conv.id))!.permission,
        AiPermission.readOnly,
      );
      expect(
        await t.store.startCall(committed.cardIds[0], write: true),
        StartCall.readOnly,
      );
      // Cards are untouched while recovery is still pending.
      final midTools = (await transcript())
          .where((m) => m.role == AiMessageRole.tool)
          .toList();
      expect(midTools.map((m) => m.state), [
        AiMessageState.allowed,
        AiMessageState.pending,
      ]);

      // Switch back to ask, make storage healthy, and tap Allow on B.
      await t.session.setPermission(AiPermission.ask);
      flakyStore.healthy = true;
      expect(await t.session.allow(cB.id), CardAnswer.notPending);
      expect(writeProbe.runs, 0);
      expect(t.engine.streamRequests, isEmpty);

      final afterTools = (await transcript())
          .where((m) => m.role == AiMessageRole.tool)
          .toList();
      expect(afterTools.map((m) => m.state), [
        AiMessageState.skipped,
        AiMessageState.skipped,
      ]);
      expect(resultTextOf(afterTools[0]), interruptedSkippedText);
      expect(resultTextOf(afterTools[1]), interruptedSkippedText);
      expect(confirmOf(afterTools[0])?.reason, 'interrupted');
      expect(confirmOf(afterTools[1])?.reason, 'interrupted');
    },
  );

  test(
    'R2 deferred read-only cleanup runs after pending-only recovery succeeds',
    () async {
      late _FlakySkipConversationStore flakyStore;
      final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
      t = await ChatHarness.create(
        tools: [writeProbe],
        makeStore: (db) => flakyStore = _FlakySkipConversationStore(
          db,
          failSkipAt: 99,
          failLatestTurn: true,
        ),
      );
      final gen = (await t.h.rows.liveById(t.installId))!.installedAt;

      final conv = await t.store.create(
        title: 'Pending deferred read-only',
        permission: AiPermission.ask,
        installId: t.installId,
        installGeneration: gen,
        model: 'gemini-2.5-flash',
      );
      await addUser(t.store, conv.id, 'go');
      final a = await addStreaming(t.store, conv.id, install: t.installId);
      final cA = ToolCallPart.parsed(
        id: 't1-r1-0',
        name: 'write_probe',
        args: const {},
      );
      final cB = ToolCallPart.parsed(
        id: 't1-r1-1',
        name: 'write_probe',
        args: const {},
      );
      await t.store.completeRound(
        messageId: a,
        finalParts: [const TextPart('x'), cA, cB],
        blob: '{"b":1}',
        calls: [
          ToolCardDraft(call: cA, needsConfirm: true),
          ToolCardDraft(call: cB, needsConfirm: true),
        ],
      );

      // Snapshot fails at open; switching to read-only persists immediately
      // while leaving cards untouched until recovery succeeds.
      expect(await t.session.open(conv.id), isTrue);
      expect(t.session.state.turnState, TurnState.error);
      await t.session.setPermission(AiPermission.readOnly);
      expect(
        (await t.store.conversation(conv.id))!.permission,
        AiPermission.readOnly,
      );
      final midTools = (await transcript())
          .where((m) => m.role == AiMessageRole.tool)
          .toList();
      expect(midTools.map((m) => m.state), [
        AiMessageState.pending,
        AiMessageState.pending,
      ]);

      // Storage becomes healthy; recovery succeeds on the pending-only round
      // and immediately runs the deferred read-only cleanup.
      flakyStore.healthy = true;
      expect(await t.session.allow(cA.id), CardAnswer.notPending);
      expect(writeProbe.runs, 0);
      final afterTools = (await transcript())
          .where((m) => m.role == AiMessageRole.tool)
          .toList();
      expect(afterTools.map((m) => m.state), [
        AiMessageState.skipped,
        AiMessageState.skipped,
      ]);
      expect(
        resultTextOf(afterTools[0]),
        notAllowedNowText(ExecRefusal.readOnly),
      );
      expect(
        resultTextOf(afterTools[1]),
        notAllowedNowText(ExecRefusal.readOnly),
      );
    },
  );

  test('deferred read-only cleanup keeps Allow B gated while A transition is '
      'paused so B is never left allowed without a flight', () async {
    late _FlakySkipConversationStore flakyStore;
    final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
    t = await ChatHarness.create(
      tools: [writeProbe],
      makeStore: (db) => flakyStore = _FlakySkipConversationStore(
        db,
        failSkipAt: 99,
        failLatestTurn: true,
      ),
    );
    final gen = (await t.h.rows.liveById(t.installId))!.installedAt;

    final conv = await t.store.create(
      title: 'Deferred cleanup race',
      permission: AiPermission.ask,
      installId: t.installId,
      installGeneration: gen,
      model: 'gemini-2.5-flash',
    );
    await addUser(t.store, conv.id, 'go');
    final a = await addStreaming(t.store, conv.id, install: t.installId);
    final cA = ToolCallPart.parsed(
      id: 't1-r1-0',
      name: 'write_probe',
      args: const {},
    );
    final cB = ToolCallPart.parsed(
      id: 't1-r1-1',
      name: 'write_probe',
      args: const {},
    );
    final committed = await t.store.completeRound(
      messageId: a,
      finalParts: [const TextPart('x'), cA, cB],
      blob: '{"b":1}',
      calls: [
        ToolCardDraft(call: cA, needsConfirm: true),
        ToolCardDraft(call: cB, needsConfirm: true),
      ],
    );

    // Opening snapshot fails so recovery stays pending.
    expect(await t.session.open(conv.id), isTrue);
    expect(t.session.state.turnState, TurnState.error);

    // Restore storage, switch to read-only, and pause just before denying A.
    flakyStore.healthy = true;
    final paused = Completer<void>();
    final release = Completer<void>();
    flakyStore
      ..pauseTransitionMessageId = committed.cardIds[0]
      ..transitionPaused = paused
      ..resumeTransition = release;

    final readOnlyFuture = t.session.setPermission(AiPermission.readOnly);
    await paused.future;

    // Permission is already persisted while cleanup holds the recovery gate.
    expect(
      (await t.store.conversation(conv.id))!.permission,
      AiPermission.readOnly,
    );

    // Switch back to ask and issue Allow B without awaiting it while A is paused.
    await t.session.setPermission(AiPermission.ask);
    final allowB = t.session.allow(cB.id);
    await pumpEventQueue();

    // Release A: cleanup must win and close B (never leave B allowed idle).
    release.complete();
    await readOnlyFuture;
    final answerB = await allowB;
    await pumpEventQueue();

    final afterTools = (await transcript())
        .where((m) => m.role == AiMessageRole.tool)
        .toList();
    expect(afterTools[0].state, AiMessageState.skipped);
    expect(afterTools[1].state, isNot(AiMessageState.allowed));
    expect(answerB, CardAnswer.notPending);
    expect(afterTools[1].state, AiMessageState.skipped);
    expect(
      resultTextOf(afterTools[0]),
      notAllowedNowText(ExecRefusal.readOnly),
    );
    expect(
      resultTextOf(afterTools[1]),
      notAllowedNowText(ExecRefusal.readOnly),
    );
    expect(writeProbe.runs, 0);
    expect(t.engine.streamRequests, isEmpty);
    expect(t.session.state.turnState, TurnState.idle);
  });

  test(
    'Stop keeps priority over gated answers during deferred read-only cleanup',
    () async {
      late _FlakySkipConversationStore flakyStore;
      final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
      final readProbe = _ProbeTool('read_probe', risk: ToolRisk.read);
      t = await ChatHarness.create(
        tools: [writeProbe, readProbe],
        makeStore: (db) => flakyStore = _FlakySkipConversationStore(
          db,
          failSkipAt: 99,
          failLatestTurn: true,
        ),
      );
      final gen = (await t.h.rows.liveById(t.installId))!.installedAt;

      final conv = await t.store.create(
        title: 'Deferred cleanup stop priority',
        permission: AiPermission.ask,
        installId: t.installId,
        installGeneration: gen,
        model: 'gemini-2.5-flash',
      );
      await addUser(t.store, conv.id, 'go');
      final a = await addStreaming(t.store, conv.id, install: t.installId);
      final cA = ToolCallPart.parsed(
        id: 't1-r1-0',
        name: 'write_probe',
        args: const {},
      );
      final cB = ToolCallPart.parsed(
        id: 't1-r1-1',
        name: 'write_probe',
        args: const {},
      );
      final cC = ToolCallPart.parsed(
        id: 't1-r1-2',
        name: 'read_probe',
        args: const {},
      );
      final committed = await t.store.completeRound(
        messageId: a,
        finalParts: [const TextPart('x'), cA, cB, cC],
        blob: '{"b":1}',
        calls: [
          ToolCardDraft(call: cA, needsConfirm: true),
          ToolCardDraft(call: cB, needsConfirm: true),
          ToolCardDraft(call: cC, needsConfirm: true),
        ],
      );

      expect(await t.session.open(conv.id), isTrue);
      expect(t.session.state.turnState, TurnState.error);

      flakyStore.healthy = true;
      final paused = Completer<void>();
      final release = Completer<void>();
      flakyStore
        ..pauseTransitionMessageId = committed.cardIds[0]
        ..transitionPaused = paused
        ..resumeTransition = release;

      final readOnlyFuture = t.session.setPermission(AiPermission.readOnly);
      await paused.future;

      await t.session.setPermission(AiPermission.ask);
      final allowB = t.session.allow(cB.id);
      final allowC = t.session.allow(cC.id);
      final stopFuture = t.session.stop();
      await pumpEventQueue();

      release.complete();
      await Future.wait([readOnlyFuture, stopFuture]);
      expect(await allowB, CardAnswer.notPending);
      expect(await allowC, CardAnswer.notPending);
      await pumpEventQueue();

      final afterTools = (await transcript())
          .where((m) => m.role == AiMessageRole.tool)
          .toList();
      expect(afterTools.map((m) => m.state), [
        AiMessageState.skipped,
        AiMessageState.skipped,
        AiMessageState.skipped,
      ]);
      expect(resultTextOf(afterTools[2]), stoppedByUserText);
      expect(writeProbe.runs, 0);
      expect(readProbe.runs, 0);
      expect(t.engine.streamRequests, isEmpty);
      expect(t.session.state.turnState, TurnState.idle);
    },
  );

  test('session detached-write guard survives A -> B -> A conversation switches '
      'and releases on late success and late error', () async {
    final readBefore = _ProbeTool('read_before');
    final readAfter = _ProbeTool('read_after');
    final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
    t = await ChatHarness.create(tools: [readBefore, readAfter, writeProbe]);
    final gen = (await t.h.rows.liveById(t.installId))!.installedAt;
    final convA = await t.store.create(
      title: 'A',
      permission: AiPermission.auto,
      installId: t.installId,
      installGeneration: gen,
      model: 'gemini-2.5-flash',
    );
    final convB = await t.store.create(
      title: 'B',
      permission: AiPermission.auto,
      installId: t.installId,
      installGeneration: gen,
      model: 'gemini-2.5-flash',
    );
    final tracker = t.container.read(aiDetachedWritesProvider);

    // Register a pending detached write while on A, then switch to B.
    expect(await t.session.open(convA.id), isTrue);
    final held1 = Completer<void>();
    tracker.track(held1.future);

    expect(await t.session.open(convB.id), isTrue);
    t.engine.rounds.add(
      ScriptedRound.calls([
        {'name': 'read_before', 'args': const <String, Object?>{}},
        {'name': 'write_probe', 'args': const <String, Object?>{}},
        {'name': 'read_after', 'args': const <String, Object?>{}},
      ]),
    );
    await t.sendAndWait('in B');
    expect(readBefore.runs, 1);
    expect(writeProbe.runs, 0);
    expect(readAfter.runs, 0);
    final bTools = (await transcript())
        .where((m) => m.role == AiMessageRole.tool)
        .toList();
    expect(bTools.map((m) => m.state), [
      AiMessageState.done,
      AiMessageState.skipped,
      AiMessageState.skipped,
    ]);
    expect(resultTextOf(bTools[1]), writeStillRunningText);
    expect(resultTextOf(bTools[2]), writeStillRunningText);

    // Return to A: write still refused while held1 is pending.
    expect(await t.session.open(convA.id), isTrue);
    t.engine.rounds.add(
      ScriptedRound.calls([
        {'name': 'write_probe', 'args': const <String, Object?>{}},
      ]),
    );
    await t.sendAndWait('in A while held');
    expect(writeProbe.runs, 0);

    // Late success releases the guard; new write in A succeeds.
    held1.complete();
    await pumpEventQueue();
    t.engine.rounds
      ..add(
        ScriptedRound.calls([
          {'name': 'write_probe', 'args': const <String, Object?>{}},
        ]),
      )
      ..add(ScriptedRound.reply('ok'));
    await t.sendAndWait('in A after ok');
    expect(writeProbe.runs, 1);

    // Second detached write tracked, switch to B, then late error releases it.
    final held2 = Completer<void>();
    final reported = <Object>[];
    tracker.track(held2.future, onError: (e, _) => reported.add(e));
    expect(await t.session.open(convB.id), isTrue);
    t.engine.rounds.add(
      ScriptedRound.calls([
        {'name': 'write_probe', 'args': const <String, Object?>{}},
      ]),
    );
    await t.sendAndWait('in B while held2');
    expect(writeProbe.runs, 1);

    held2.completeError(StateError('late err'));
    await pumpEventQueue();
    expect(reported, hasLength(1));

    t.engine.rounds
      ..add(
        ScriptedRound.calls([
          {'name': 'write_probe', 'args': const <String, Object?>{}},
        ]),
      )
      ..add(ScriptedRound.reply('ok'));
    await t.sendAndWait('in B after err');
    expect(writeProbe.runs, 2);
  });

  test(
    'a version change keeps blobs; the next send flattens older turns',
    () async {
      await start();
      final chat = await t.session.newConversation();
      await t.store.bind(
        chat,
        installId: t.installId,
        installGeneration: (await t.h.rows.liveById(t.installId))!.installedAt,
        model: 'gemini-2.5-flash',
      );
      await addUser(t.store, chat, 'earlier question');
      // A round that an older version of the plugin made (version 0).
      final a = await addStreaming(t.store, chat, install: t.installId);
      final r = await t.store.completeRound(
        messageId: a,
        finalParts: [const TextPart('earlier answer'), call('t1-r1-0')],
        blob: '{"b":1}',
        calls: [ToolCardDraft(call: call('t1-r1-0'), needsConfirm: false)],
      );
      await finishCard(t.store, r.cardIds.single, 't1-r1-0');
      await t.store.stampPluginVersion(a, 0);

      await t.sendAndWait('next question');

      final sent = jsonEncode(t.engine.inputs.single['messages']);
      expect(sent, contains('earlier answer'));
      expect(sent, isNot(contains('tool_call')));
      expect(sent, isNot(contains('"provider"')));
      expect(
        (await t.store.messages(
          chat,
          limit: 100,
        )).any((m) => m.providerJson == '{"b":1}'),
        isTrue,
        reason: 'the blob stays stored',
      );
    },
  );

  test(
    'replayQueue plays the replaced queue; older turns are refused',
    () async {
      await start();
      t.engine.rounds
        ..add(
          ScriptedRound.calls([
            {'name': 'swap_queue', 'args': <String, Object?>{}},
          ]),
        )
        ..add(ScriptedRound.reply('swapped'));
      await t.sendAndWait('swap');
      final tool = (await transcript()).firstWhere(
        (m) => m.role == AiMessageRole.tool,
      );

      expect(await t.session.replayQueue(tool.id), ReplayResult.played);
      expect(t.playbackWrite.plays.single.ids, [1, 2, 3]);
      expect(t.playbackWrite.plays.single.startIndex, 1);

      await t.sendAndWait('another');
      expect(await t.session.replayQueue(tool.id), ReplayResult.notLatestTurn);
      expect(t.playbackWrite.plays, hasLength(1));
    },
  );

  test('replayQueue starts at the second copy of a repeated song', () async {
    await start(swap: const SwapQueueTool(tracks: [1, 2, 1], playing: 2));
    t.engine.rounds
      ..add(
        ScriptedRound.calls([
          {'name': 'swap_queue', 'args': <String, Object?>{}},
        ]),
      )
      ..add(ScriptedRound.reply('swapped'));
    await t.sendAndWait('swap');
    final tool = (await transcript()).firstWhere(
      (m) => m.role == AiMessageRole.tool,
    );
    expect(await t.session.replayQueue(tool.id), ReplayResult.played);
    expect(t.playbackWrite.plays.single.startIndex, 2);
  });

  test('replayQueue plays online songs of the replaced queue', () async {
    await start(library: FakeLibrary(trackCount: 2, remoteIds: {3}));
    t.engine.rounds
      ..add(
        ScriptedRound.calls([
          {'name': 'swap_queue', 'args': <String, Object?>{}},
        ]),
      )
      ..add(ScriptedRound.reply('swapped'));
    await t.sendAndWait('swap');
    final tool = (await transcript()).firstWhere(
      (m) => m.role == AiMessageRole.tool,
    );
    expect(await t.session.replayQueue(tool.id), ReplayResult.played);
    expect(t.playbackWrite.plays.single.ids, [1, 2, 3]);
  });

  test('replayQueue dropped by a play started during its reads', () async {
    final library = _HeldLibrary();
    await start(library: library);
    t.engine.rounds
      ..add(
        ScriptedRound.calls([
          {'name': 'swap_queue', 'args': <String, Object?>{}},
        ]),
      )
      ..add(ScriptedRound.reply('swapped'));
    await t.sendAndWait('swap');
    final tool = (await transcript()).firstWhere(
      (m) => m.role == AiMessageRole.tool,
    );

    library.hold = true;
    final replay = t.session.replayQueue(tool.id);
    await pumpEventQueue();
    // A row tap while the replay still reads.
    t.container.read(playRequestsProvider.notifier).begin();
    library.release.complete();
    expect(await replay, ReplayResult.superseded);
    expect(t.playbackWrite.plays, isEmpty);
  });

  test('turn state follows streaming, tools, confirm and idle', () async {
    await start();
    final seen = <TurnState>[];
    t.container.listen(
      chatSessionProvider.select((s) => s.turnState),
      (_, s) => seen.add(s),
    );
    await t.session.newConversation();
    t.engine.rounds
      ..add(
        ScriptedRound.calls([
          {
            'name': 'create_playlist',
            'args': {'name': 'Trip', 'trackIds': <int>[]},
          },
        ]),
      )
      ..add(ScriptedRound.reply('Made it'));

    await t.sendAndWait('make a playlist');
    expect(t.session.state.turnState, TurnState.awaitingConfirm);
    final card = (await transcript()).lastWhere(
      (m) => m.role == AiMessageRole.tool,
    );
    expect(card.state, AiMessageState.pending);

    await t.session.allow(callOf(card)!.id);
    await until(() => t.session.state.turnState == TurnState.idle);

    expect(seen, [
      TurnState.streaming,
      TurnState.awaitingConfirm,
      TurnState.runningTools,
      TurnState.streaming,
      TurnState.idle,
    ]);
    expect((await transcript()).last.parts, [const TextPart('Made it')]);
  });

  for (final mode in [AiPermission.auto, AiPermission.ask]) {
    test(
      'two tool rounds then the answer in ${mode.name} mode, replayed after reopening',
      () async {
        await start();
        await t.session.newConversation();
        await t.session.setPermission(mode);
        t.engine.rounds
          ..add(
            ScriptedRound.calls([
              {'name': 'list_playlists', 'args': <String, Object?>{}},
            ]),
          )
          ..add(
            ScriptedRound.calls([
              {
                'name': 'create_playlist',
                'args': {'name': 'Trip', 'trackIds': <int>[]},
              },
            ]),
          )
          ..add(ScriptedRound.reply('All done'));

        await t.sendAndWait('plan it');
        if (mode == AiPermission.ask) {
          final card = (await transcript()).lastWhere(
            (m) => m.role == AiMessageRole.tool,
          );
          expect(await t.session.allow(callOf(card)!.id), CardAnswer.accepted);
          await until(() => t.session.state.turnState == TurnState.idle);
        }

        final id = openId();
        await t.session.newConversation(); // leaves a non-empty chat behind
        await t.session.open(id);
        final rows = await transcript();
        expect(rows.where((m) => m.role == AiMessageRole.tool), hasLength(2));
        expect(rows.last.parts, [const TextPart('All done')]);
        expect(rows.last.state, AiMessageState.complete);
        expect(t.engine.streamRequests, hasLength(3));
      },
    );
  }

  test('09-R03: composer send whose append fails leaves open cards pending and '
      'records NoticeSendFailed', () async {
    t = await ChatHarness.create(
      makeStore: (db) => ConversationStore(
        db,
        limits: const ConversationStoreLimits(partsJsonBytes: 512),
      ),
    );
    await t.session.newConversation();
    t.engine.rounds.add(
      ScriptedRound.calls([
        {
          'name': 'create_playlist',
          'args': {'name': 'Trip', 'trackIds': <int>[]},
        },
      ]),
    );
    await t.sendAndWait('make playlist');
    expect(t.session.state.turnState, TurnState.awaitingConfirm);

    // Oversize user text fails the append (not the skip): atomic
    // closeOpenCards leaves the pending card untouched and records
    // NoticeSendFailed. Two separate writes (skip then append) would skip the
    // card before append throws.
    final notice = t.container.read(composerSendNoticeProvider.notifier);
    final result = await sendFromComposer(
      session: t.session,
      notice: notice,
      text: 'x' * 600,
    );
    expect(result, isA<SendFailed>());
    expect(
      t.container.read(composerSendNoticeProvider),
      isA<NoticeSendFailed>(),
    );
    final cards = (await transcript())
        .where((m) => m.role == AiMessageRole.tool)
        .toList();
    expect(cards.map((c) => c.state), [AiMessageState.pending]);
  });

  test('K5: replacement driver with Stop debt closes cards on open when '
      'healthy and shows error (not awaitingConfirm) when failing', () async {
    late _FlakySkipConversationStore flakyStore;
    final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
    t = await ChatHarness.create(
      tools: [writeProbe],
      makeStore: (db) =>
          flakyStore = _FlakySkipConversationStore(db, failSkipAt: 0)
            ..healthy = true,
    );
    final convId = await t.session.newConversation();
    t.engine.rounds.add(
      ScriptedRound.calls([
        {'name': 'write_probe', 'args': <String, Object?>{}},
      ]),
    );
    await t.sendAndWait('run write');
    final card = (await transcript()).lastWhere(
      (m) => m.role == AiMessageRole.tool,
    );
    final callId = callOf(card)!.id;

    // Stop fails on closeOpenCards: session-scoped latch is set.
    flakyStore.healthy = false;
    await t.session.stop();
    expect(t.session.state.turnState, TurnState.error);
    expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isTrue);

    // 1) Failure outcome on replacement driver: switch away and back while
    // storage still fails -> state is error with internalErrorView (never
    // awaitingConfirm with live Allow buttons), debt stays set.
    await t.session.newConversation();
    expect(await t.session.open(convId), isTrue);
    expect(t.session.state.turnState, TurnState.error);
    expect(t.session.state.lastView, internalErrorView);
    expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isTrue);

    // 2) Success outcome on replacement driver: switch away, restore storage,
    // reopen -> Stop close commits before inspect(), cards already show as
    // stopped, debt cleared, and Allow never runs write_probe.
    await t.session.newConversation();
    flakyStore.healthy = true;
    expect(await t.session.open(convId), isTrue);
    expect(t.session.state.turnState, TurnState.idle);
    expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isFalse);
    final afterOpen = (await transcript()).lastWhere(
      (m) => m.role == AiMessageRole.tool,
    );
    expect(afterOpen.state, AiMessageState.skipped);
    expect(resultTextOf(afterOpen), stoppedByUserText);

    expect(await t.session.allow(callId), CardAnswer.notPending);
    expect(writeProbe.runs, 0);
  });

  test('K3: failed delete and deleteAll keep Stop debt; successful single '
      'delete keeps other conversations debt', () async {
    for (final deleteAllPath in [false, true]) {
      late _FlakySkipConversationStore flakyStore;
      final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
      t = await ChatHarness.create(
        tools: [writeProbe],
        makeStore: (db) =>
            flakyStore = _FlakySkipConversationStore(db, failSkipAt: 0)
              ..healthy = true,
      );
      final convId = await t.session.newConversation();
      t.engine.rounds.add(
        ScriptedRound.calls([
          {'name': 'write_probe', 'args': <String, Object?>{}},
        ]),
      );
      await t.sendAndWait('run write');
      final card = (await transcript()).lastWhere(
        (m) => m.role == AiMessageRole.tool,
      );
      final callId = callOf(card)!.id;

      // Fail parked Stop -> debt recorded.
      flakyStore.healthy = false;
      await t.session.stop();
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isTrue);

      // Fail delete / deleteAll -> debt must remain set.
      if (deleteAllPath) {
        flakyStore.failDeleteAll = true;
        await expectLater(t.session.deleteAll(), throwsStateError);
        flakyStore.failDeleteAll = false;
      } else {
        flakyStore.failDelete = true;
        await expectLater(t.session.delete(convId), throwsStateError);
        flakyStore.failDelete = false;
      }
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isTrue);

      // Reopen with storage healthy: Stop commits first, Allow runs zero tools.
      flakyStore.healthy = true;
      expect(await t.session.open(convId), isTrue);
      expect(await t.session.allow(callId), CardAnswer.notPending);
      expect(writeProbe.runs, 0);
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isFalse);
      final after = (await transcript()).lastWhere(
        (m) => m.role == AiMessageRole.tool,
      );
      expect(after.state, AiMessageState.skipped);
      expect(resultTextOf(after), stoppedByUserText);
      await t.dispose();
    }

    // Successful single delete keeps another conversation's Stop debt.
    late _FlakySkipConversationStore flakyStore;
    final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
    t = await ChatHarness.create(
      tools: [writeProbe],
      makeStore: (db) =>
          flakyStore = _FlakySkipConversationStore(db, failSkipAt: 0)
            ..healthy = true,
    );
    final convA = await t.session.newConversation();
    t.engine.rounds.add(
      ScriptedRound.calls([
        {'name': 'write_probe', 'args': <String, Object?>{}},
      ]),
    );
    await t.sendAndWait('write A');
    final cardA = (await transcript()).lastWhere(
      (m) => m.role == AiMessageRole.tool,
    );
    final callIdA = callOf(cardA)!.id;
    flakyStore.healthy = false;
    await t.session.stop();
    expect(t.container.read(aiStopDebtProvider).hasDebt(convA), isTrue);

    flakyStore.healthy = true;
    final convB = await t.session.newConversation();
    t.engine.rounds.add(ScriptedRound.reply('hi'));
    await t.sendAndWait('hello B');
    await t.session.delete(convB);
    expect(t.container.read(aiStopDebtProvider).hasDebt(convA), isTrue);

    expect(await t.session.open(convA), isTrue);
    expect(await t.session.allow(callIdA), CardAnswer.notPending);
    expect(writeProbe.runs, 0);
    final afterA = (await transcript()).lastWhere(
      (m) => m.role == AiMessageRole.tool,
    );
    expect(afterA.state, AiMessageState.skipped);
    expect(resultTextOf(afterA), stoppedByUserText);
  });

  test(
    'K4: queued Stop during a failed composer send with a pending card '
    'surfaces NoticeSendFailed and Stop error without running the card',
    () async {
      late _FlakySkipConversationStore flakyStore;
      final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
      t = await ChatHarness.create(
        tools: [writeProbe],
        makeStore: (db) =>
            flakyStore = _FlakySkipConversationStore(db, failSkipAt: 0)
              ..healthy = true,
      );
      final convId = await t.session.newConversation();
      t.engine.rounds.add(
        ScriptedRound.calls([
          {'name': 'write_probe', 'args': <String, Object?>{}},
        ]),
      );
      await t.sendAndWait('run write');
      final card = (await transcript()).lastWhere(
        (m) => m.role == AiMessageRole.tool,
      );
      final callId = callOf(card)!.id;
      expect(t.session.state.turnState, TurnState.awaitingConfirm);

      final hold = Completer<void>();
      flakyStore
        ..holdAppendUser = hold
        ..reachedAppendUser = Completer<void>()
        ..failAppendUser = true;

      final notice = t.container.read(composerSendNoticeProvider.notifier);
      final sendFuture = sendFromComposer(
        session: t.session,
        notice: notice,
        text: 'never mind',
      );
      await flakyStore.reachedAppendUser!.future;
      final stopFuture = t.session.stop();
      hold.complete();

      expect(await sendFuture, isA<SendFailed>());
      await stopFuture;
      expect(
        t.container.read(composerSendNoticeProvider),
        isA<NoticeSendFailed>(),
      );
      expect(t.session.state.turnState, TurnState.error);
      expect(t.session.state.lastView, internalErrorView);
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isTrue);

      // Card never runs on subsequent Allow once storage is healthy.
      flakyStore.failAppendUser = false;
      expect(await t.session.allow(callId), CardAnswer.notPending);
      expect(writeProbe.runs, 0);
      final after = (await transcript()).lastWhere(
        (m) => m.role == AiMessageRole.tool,
      );
      expect(after.state, AiMessageState.skipped);
      expect(resultTextOf(after), stoppedByUserText);
    },
  );

  test('P1: invalidating chatSessionProvider during a held failing Stop close '
      'preserves the latch across reopen before and after releasing old flight', () async {
    final records = <LogRecord>[];
    final logSub = Logger('ai.chat').onRecord.listen(records.add);
    addTearDown(logSub.cancel);

    void expectOnlyInjectedCloseErrors() {
      for (final r in records) {
        if (r.error == null) continue;
        expect(
          r.error.toString(),
          contains('injected session close failure'),
          reason: 'unexpected logged error: ${r.error}',
        );
      }
    }

    // 1) Reopen BEFORE releasing the old failing flight (while storage still
    // fails), then release the old flight, then restore storage and commit.
    {
      late _FlakySkipConversationStore flakyStore;
      final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
      t = await ChatHarness.create(
        tools: [writeProbe],
        makeStore: (db) =>
            flakyStore = _FlakySkipConversationStore(db, failSkipAt: 0)
              ..healthy = true,
      );
      final convId = await t.session.newConversation();
      t.engine.rounds.add(
        ScriptedRound.calls([
          {'name': 'write_probe', 'args': <String, Object?>{}},
        ]),
      );
      await t.sendAndWait('run write');
      final card = (await transcript()).lastWhere(
        (m) => m.role == AiMessageRole.tool,
      );
      final callId = callOf(card)!.id;

      final holdClose = Completer<void>();
      final reachedClose = Completer<void>();
      flakyStore
        ..healthy = false
        ..holdClose = holdClose
        ..reachedClose = reachedClose;

      final stopFuture = t.session.stop();
      await reachedClose.future;
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isTrue);

      // Invalidate chatSessionProvider while the failing close is held.
      t.container.invalidate(chatSessionProvider);

      // Reopen BEFORE releasing the old flight while storage still fails.
      expect(await t.session.open(convId), isTrue);
      expect(t.session.state.turnState, TurnState.error);
      expect(t.session.state.lastView, internalErrorView);
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isTrue);
      expect(await t.session.allow(callId), CardAnswer.notPending);
      expect(writeProbe.runs, 0);

      // Release the old failing flight: no disposed-Ref exception, debt stays.
      holdClose.complete();
      await stopFuture;
      expectOnlyInjectedCloseErrors();
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isTrue);

      // Restore storage and reopen: close commits, debt clears, zero runs.
      await t.session.newConversation();
      flakyStore.healthy = true;
      expect(await t.session.open(convId), isTrue);
      expect(t.session.state.turnState, TurnState.idle);
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isFalse);
      expect(await t.session.allow(callId), CardAnswer.notPending);
      expect(writeProbe.runs, 0);
      final after = (await transcript()).lastWhere(
        (m) => m.role == AiMessageRole.tool,
      );
      expect(after.state, AiMessageState.skipped);
      expect(resultTextOf(after), stoppedByUserText);
      await t.dispose();
      records.clear();
    }

    // 2) Reopen AFTER releasing the old failing flight (storage healthy on
    // reopen): old flight fails without disposed-Ref exception and leaves
    // debt set; reopen closes the pending-only round and never executes it.
    {
      late _FlakySkipConversationStore flakyStore;
      final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
      t = await ChatHarness.create(
        tools: [writeProbe],
        makeStore: (db) =>
            flakyStore = _FlakySkipConversationStore(db, failSkipAt: 0)
              ..healthy = true,
      );
      final convId = await t.session.newConversation();
      t.engine.rounds.add(
        ScriptedRound.calls([
          {'name': 'write_probe', 'args': <String, Object?>{}},
        ]),
      );
      await t.sendAndWait('run write');
      final card = (await transcript()).lastWhere(
        (m) => m.role == AiMessageRole.tool,
      );
      final callId = callOf(card)!.id;

      final holdClose = Completer<void>();
      final reachedClose = Completer<void>();
      flakyStore
        ..healthy = false
        ..holdClose = holdClose
        ..reachedClose = reachedClose;

      final stopFuture = t.session.stop();
      await reachedClose.future;
      t.container.invalidate(chatSessionProvider);

      // Release old failing flight before reopening.
      holdClose.complete();
      await stopFuture;
      expectOnlyInjectedCloseErrors();
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isTrue);

      // Reopen healthy: Stop debt closes pending-only card; Allow never runs.
      flakyStore.healthy = true;
      expect(await t.session.open(convId), isTrue);
      expect(t.session.state.turnState, TurnState.idle);
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isFalse);
      expect(await t.session.allow(callId), CardAnswer.notPending);
      expect(writeProbe.runs, 0);
      final after = (await transcript()).lastWhere(
        (m) => m.role == AiMessageRole.tool,
      );
      expect(after.state, AiMessageState.skipped);
      expect(resultTextOf(after), stoppedByUserText);
      await t.dispose();
      records.clear();
    }

    // 3) Token ownership: a stale succeeding close from an invalidated
    // driver cannot clear newer Stop debt registered by a replacement driver.
    {
      late _FlakySkipConversationStore flakyStore;
      final writeProbe = _ProbeTool('write_probe', risk: ToolRisk.write);
      t = await ChatHarness.create(
        tools: [writeProbe],
        makeStore: (db) =>
            flakyStore = _FlakySkipConversationStore(db, failSkipAt: 0)
              ..healthy = true,
      );
      final convId = await t.session.newConversation();
      t.engine.rounds.add(
        ScriptedRound.calls([
          {'name': 'write_probe', 'args': <String, Object?>{}},
        ]),
      );
      await t.sendAndWait('run write');

      final holdOldClose = Completer<void>();
      final reachedOldClose = Completer<void>();
      flakyStore
        ..healthy = true
        ..holdClose = holdOldClose
        ..reachedClose = reachedOldClose;

      final oldStop = t.session.stop();
      await reachedOldClose.future;
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isTrue);

      // Invalidate and reopen while storage fails: replacement registers a
      // newer token and fails.
      t.container.invalidate(chatSessionProvider);
      flakyStore.healthy = false;
      expect(await t.session.open(convId), isTrue);
      expect(t.session.state.turnState, TurnState.error);
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isTrue);

      // Now release the old driver's close (which succeeds on healthy store):
      // its stale token must not clear the newer debt.
      flakyStore.healthy = true;
      holdOldClose.complete();
      await oldStop;
      expectOnlyInjectedCloseErrors();
      expect(t.container.read(aiStopDebtProvider).hasDebt(convId), isTrue);
    }
  });
}

/// A library whose `playableOf` waits for the test once [hold] is set.
class _HeldLibrary extends FakeLibrary {
  bool hold = false;
  final release = Completer<void>();

  @override
  Future<({List<TrackRow> visible, List<int> absent})> playableOf(
    List<int> ids,
  ) async {
    if (hold) await release.future;
    return super.playableOf(ids);
  }
}
