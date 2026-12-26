import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_rows.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/data/loop_store_adapter.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/parts_codec.dart';
import 'package:hilody/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:hilody/src/ai/domain/input/history_turns.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_driver.dart';
import 'package:hilody/src/ai/domain/loop/loop_ports.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/loop/may_execute.dart';
import 'package:hilody/src/ai/domain/output/chat_outcome.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/state/chat_view/message_view.dart';
import 'package:hilody/src/ai/state/stored_error_card.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/item_caps.dart';
import 'package:hilody/src/ai/domain/tools/queue_write_tools.dart';
import 'package:hilody/src/ai/domain/tools/read_tools.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/ai/domain/tools/write_tool_base.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../../support/async_settle.dart';
import '../tools/fake_tool_env.dart';
import 'loop_fixtures.dart';

class _CountingPlayback extends FakePlayback {
  int nowPlayingCalls = 0;

  @override
  Future<NowPlayingSnapshot> nowPlaying() {
    nowPlayingCalls++;
    return super.nowPlaying();
  }
}

class _CrashAfterCommitStore extends LoopStoreAdapter {
  _CrashAfterCommitStore(super.store, this.onAfterCommit);

  final Future<void> Function() onAfterCommit;
  bool _fired = false;

  @override
  Future<RoundCommit?> completeRound(
    int messageId, {
    required List<AiPart> parts,
    String? blob,
    List<CardDraft> calls = const [],
  }) async {
    final res = await super.completeRound(
      messageId,
      parts: parts,
      blob: blob,
      calls: calls,
    );
    if (!_fired && res != null) {
      _fired = true;
      await onAfterCommit();
      throw StateError('crash right after commit');
    }
    return res;
  }
}

class _FailTransitionStore extends LoopStoreAdapter {
  _FailTransitionStore(
    super.store, {
    required this.failFrom,
    required this.failTo,
    this.skipFirst = 0,
    this.failAll = false,
    this.alsoFailSkip = false,
  });

  final AiMessageState failFrom;
  final AiMessageState failTo;
  final int skipFirst;
  final bool failAll;
  final bool alsoFailSkip;
  int seen = 0;
  int thrown = 0;

  @override
  Future<bool> transition(
    int messageId, {
    required AiMessageState from,
    required AiMessageState to,
    List<AiPart>? parts,
    LoopError? error,
  }) {
    if (alsoFailSkip &&
        from == AiMessageState.allowed &&
        to == AiMessageState.skipped) {
      thrown++;
      throw StateError('injected skip failure');
    }
    if (from == failFrom && to == failTo) {
      seen++;
      if (seen > skipFirst && (failAll || thrown == 0)) {
        thrown++;
        throw StateError('injected transition failure');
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

  @override
  Future<int?> closeOpenCards(
    int conversationId, {
    required List<AiPart>? Function(AiMessage card) skipParts,
    List<AiPart>? appendUser,
  }) {
    if (appendUser == null &&
        (alsoFailSkip ||
            (failTo == AiMessageState.skipped && (failAll || thrown == 0)))) {
      thrown++;
      throw StateError('injected closeOpenCards failure');
    }
    return super.closeOpenCards(
      conversationId,
      skipParts: skipParts,
      appendUser: appendUser,
    );
  }
}

class _PauseLatestTurnStore extends LoopStoreAdapter {
  _PauseLatestTurnStore(super.store, {required this.pauseOnCall});

  final int pauseOnCall;
  final entered = Completer<void>();
  final release = Completer<void>();
  int _calls = 0;

  @override
  Future<List<HistoryRow>> latestTurn(int conversationId) async {
    _calls++;
    if (_calls == pauseOnCall) {
      if (!entered.isCompleted) entered.complete();
      await release.future;
    }
    return super.latestTurn(conversationId);
  }
}

class _RaceOnSkipStore extends LoopStoreAdapter {
  _RaceOnSkipStore(
    super.store, {
    required this.targetCardId,
    required this.onBeforeFirstSkip,
    this.alwaysReturnFalse = false,
  });

  final int targetCardId;
  final Future<void> Function() onBeforeFirstSkip;
  final bool alwaysReturnFalse;
  bool _raced = false;

  @override
  Future<bool> transition(
    int messageId, {
    required AiMessageState from,
    required AiMessageState to,
    List<AiPart>? parts,
    LoopError? error,
  }) async {
    if (messageId == targetCardId && to == AiMessageState.skipped) {
      if (alwaysReturnFalse) return false;
      if (!_raced && from == AiMessageState.pending) {
        _raced = true;
        await onBeforeFirstSkip();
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

class _LateErrorWriteTool extends WriteTool {
  const _LateErrorWriteTool(this.pending, {this.onStart});

  final Completer<ToolOutcome> pending;
  final void Function(bool Function() cancelled)? onStart;

  @override
  String get name => 'late_write';

  @override
  String get description => 'late error write';

  @override
  AiToolGroup get group => AiToolGroup.queueEdit;

  @override
  Map<String, Object?> get parameters => const {'type': 'object'};

  @override
  Future<WritePlan> plan(Map<String, Object?> args, ToolEnv env) async =>
      const WritePlan.refuse('unused');

  @override
  Future<ToolOutcome> run(Map<String, Object?> args, ToolEnv env) {
    onStart?.call(env.cancelled);
    return pending.future;
  }
}

class _HangingPlayableLibrary extends FakeLibrary {
  _HangingPlayableLibrary(this.gate);

  final Completer<void> gate;

  @override
  Future<({List<TrackRow> visible, List<int> absent})> playableOf(
    List<int> ids,
  ) async {
    await gate.future;
    return super.playableOf(ids);
  }
}

FakeTool _write(
  String name, {
  Future<ToolOutcome> Function(Map<String, Object?>, ToolEnv)? onRun,
}) => FakeTool(
  name,
  risk: ToolRisk.write,
  group: AiToolGroup.queueEdit,
  onRun: onRun,
);

void main() {
  late Rig rig;
  tearDown(() => rig.dispose());

  Future<void> rewriteCall(AiMessage card, Map<String, Object?> args) async {
    final parts = [
      for (final p in card.parts)
        p is ToolCallPart
            ? ToolCallPart.parsed(id: p.id, name: p.name, args: args)
            : p,
    ];
    await (rig.db.update(rig.db.aiMessages)..where((m) => m.id.equals(card.id)))
        .write(AiMessagesCompanion(partsJson: Value(encodeParts(parts))));
  }

  group('Allow bound to the call the user saw', () {
    test('Allow stores the hash of the call with the card', () async {
      rig = await Rig.create();
      final card = (await rig.seedRound(['write_a'], confirm: true)).single;
      final call = callOf(card)!;
      expect(await rig.driver.allow(call.id), CardAnswer.accepted);
      await rig.driver.inFlight;

      final done = (await rig.cards()).single;
      expect(done.state, AiMessageState.done);
      expect(confirmOf(done)!.approvalHash, callHash(call));
      expect(rig.tool('write_a').runs, hasLength(1));
    });

    test('a call changed after Allow does not run after a restart', () async {
      rig = await Rig.create(script: [replies('ok')]);
      final card = (await rig.seedRound(['write_a'], confirm: true)).single;
      // The user allowed it; the app died before it ran, and the stored call
      // was changed meanwhile.
      await rig.store.resolveConfirm(
        card.id,
        ConfirmStatus.allowed,
        approvalHash: callHash(callOf(card)!),
      );
      await rewriteCall((await rig.store.message(card.id))!.message, {
        'tag': 'other',
      });

      final restarted = rig.newDriver();
      await ((await restarted.retry()) as DriverStarted).done;

      final after = (await rig.cards()).single;
      expect(after.state, AiMessageState.skipped);
      expect(
        resultText(after),
        contains('the call changed after it was allowed'),
      );
      expect(rig.tool('write_a').runs, isEmpty);
      await restarted.dispose();
    });

    test('the same stored call runs after a restart', () async {
      rig = await Rig.create(script: [replies('ok')]);
      final card = (await rig.seedRound(['write_a'], confirm: true)).single;
      await rig.store.resolveConfirm(
        card.id,
        ConfirmStatus.allowed,
        approvalHash: callHash(callOf(card)!),
      );
      final restarted = rig.newDriver();
      await ((await restarted.retry()) as DriverStarted).done;
      expect((await rig.cards()).single.state, AiMessageState.done);
      expect(rig.tool('write_a').runs, hasLength(1));
      await restarted.dispose();
    });
  });

  group('a blob over its cap', () {
    Step bigBlobReply(String tool) =>
        (ctl) async => RunOk(
          jsonEncode({
            'finish': 'tool_calls',
            'text': 'looking',
            'toolCalls': [toolCall(tool)],
            'provider': {'blob': 'x' * (300 * 1024)},
          }),
          pluginVersion: '3',
        );

    test(
      'ends the turn: the calls do not run and the turn is flattened',
      () async {
        rig = await Rig.create(
          permission: AiPermission.auto,
          script: [bigBlobReply('read_a'), replies('never asked')],
        );
        await rig.send('go');

        expect(rig.runner.runs, 1);
        expect(rig.tool('read_a').runs, isEmpty);
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView?.card, ChatCardKind.tooLarge);
        final stored = await rig.store.messages(rig.conv.id, limit: 100);
        expect(stored.every((m) => m.providerJson == null), isTrue);
        expect(
          stored.expand((m) => m.message.parts).whereType<ToolCallPart>(),
          isEmpty,
        );
        expect(rig.errors, isEmpty);
      },
    );

    test('a call that waited for Allow is denied and keeps its card', () async {
      rig = await Rig.create(script: [bigBlobReply('write_a')]);
      await rig.send('go');

      expect(rig.tool('write_a').runs, isEmpty);
      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.skipped);
      final confirm = confirmOf(card)!;
      expect(confirm.status, ConfirmStatus.denied);
      expect(confirm.reason, 'too_large');
    });

    test('blob over cap with read, ask write and limit write stores all three '
        'skipped too-large atomically; crash after commit leaves nothing '
        'runnable and live + reloaded views are too-large', () async {
      final playbackWrite = FakePlaybackWrite();
      Step bigComboReply() =>
          (ctl) async => RunOk(
            jsonEncode({
              'finish': 'tool_calls',
              'text': 'looking',
              'toolCalls': [
                toolCall('read_a'),
                toolCall('write_a'),
                toolCall('remove_from_queue', {
                  'entryIds': [for (var i = 1; i <= 51; i++) i],
                }),
              ],
              'provider': {'blob': 'x' * (300 * 1024)},
            }),
            pluginVersion: '3',
          );

      // 1. Crash right after completeRound commits (before endTurn flattens).
      rig = await Rig.create(
        permission: AiPermission.ask,
        tools: [
          FakeTool('read_a'),
          _write('write_a'),
          const RemoveFromQueueTool(),
        ],
        script: [bigComboReply(), replies('never')],
      );
      rig.env.toolEnv = fakeEnv(playbackWrite: playbackWrite);
      var hookFired = 0;
      late List<AiMessage> rowsAtCommit;
      late List<AiMessage> cardsAtCommit;
      late List<StoredMessage> openAtCommit;
      final crashStore = _CrashAfterCommitStore(rig.store, () async {
        hookFired++;
        // Capture immediately after commit, before any driver follow-up write;
        // assertions run outside the flight so the driver's catch-all cannot
        // swallow a failing expect.
        rowsAtCommit = await rig.rows();
        cardsAtCommit = await rig.cards();
        openAtCommit = await rig.store.openToolCards(rig.conv.id);
      });
      await rig.driver.dispose();
      rig.driver = LoopDriver(
        conversationId: rig.conv.id,
        store: crashStore,
        runner: rig.runner,
        env: rig.env,
        now: () => rig.clock(),
        newBoundary: () => 'kfixedbound',
        onInternalError: (e, s) => rig.errors.add(e),
      );

      await rig.send('go');
      expect(hookFired, 1);
      expect(rig.errors, [
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'crash right after commit',
        ),
      ]);
      expect(cardStates(cardsAtCommit), [
        'read_a:skipped',
        'write_a:skipped',
        'remove_from_queue:skipped',
      ]);
      for (final c in cardsAtCommit) {
        expect(resultText(c), tooLargeSkippedText);
        expect(c.parts.whereType<ErrorPart>(), isEmpty);
      }
      expect(confirmOf(cardsAtCommit[1])!.status, ConfirmStatus.denied);
      expect(confirmOf(cardsAtCommit[1])!.reason, 'too_large');
      expect(openAtCommit, isEmpty);
      expect(await rig.store.openToolCards(rig.conv.id), isEmpty);

      // Immediately after commit (before any retry), the UI path already
      // renders the too-large error card on the assistant row.
      final itemsAtCommit = chatItemsOf(rowsAtCommit);
      final errorCardAtCommit = itemsAtCommit.whereType<ChatCardItem>().first;
      expect(errorCardAtCommit.message.role, AiMessageRole.assistant);
      expect(errorCardAtCommit.message.state, AiMessageState.error);
      final partAtCommit = errorCardAtCommit.message.parts
          .whereType<ErrorPart>()
          .single;
      expect(partAtCommit.code, 'too_large');
      expect(
        cardOfStoredError(
          code: partAtCommit.code,
          kind: partAtCommit.kind,
        ).card,
        ChatCardKind.tooLarge,
      );

      // Reload on a fresh driver: inspection already reports error + too-large
      // card before any retry; retry runs no model round and flattens.
      final restarted = rig.newDriver();
      await restarted.inspect();
      expect(restarted.turnState, TurnState.error);
      expect(restarted.lastView?.card, ChatCardKind.tooLarge);

      await ((await restarted.retry()) as DriverStarted).done;
      expect(rig.runner.runs, 1);
      expect(rig.tool('read_a').runs, isEmpty);
      expect(rig.tool('write_a').runs, isEmpty);
      expect(playbackWrite.removals, isEmpty);
      expect(restarted.turnState, TurnState.error);
      expect(restarted.lastView?.card, ChatCardKind.tooLarge);
      final afterReload = await rig.rows();
      expect(
        afterReload
            .expand((m) => m.parts)
            .whereType<ErrorPart>()
            .where((p) => p.code == limitReachedCode),
        isEmpty,
      );
      final assistants = afterReload
          .where((m) => m.role == AiMessageRole.assistant)
          .toList();
      expect(assistants, hasLength(1));
      expect(assistants.single.state, AiMessageState.error);
      expect(
        assistants.single.parts.whereType<ErrorPart>().single.code,
        'too_large',
      );
      await restarted.dispose();

      // 2. Normal completion (no crash): live view is too-large, and after
      // flattening no limit card survives on reload.
      await rig.dispose();
      rig = await Rig.create(
        permission: AiPermission.ask,
        tools: [
          FakeTool('read_a'),
          _write('write_a'),
          const RemoveFromQueueTool(),
        ],
        script: [bigComboReply(), replies('never')],
      );
      await rig.send('go');
      expect(rig.driver.turnState, TurnState.error);
      expect(rig.driver.lastView?.card, ChatCardKind.tooLarge);
      final rows = await rig.rows();
      expect(
        rows
            .expand((m) => m.parts)
            .whereType<ErrorPart>()
            .where((p) => p.code == limitReachedCode),
        isEmpty,
      );
      final surviving = await rig.cards();
      expect(surviving, hasLength(1));
      expect(surviving.single.state, AiMessageState.skipped);
      expect(confirmOf(surviving.single)!.reason, 'too_large');
      expect(rig.errors, isEmpty);
    });

    test(
      'calls-only oversized reply (auto write, no confirm) keeps its too-large '
      'card after endTurn and reload without retrying a model round',
      () async {
        final pw = FakePlaybackWrite();
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: const [QueueTracksTool()],
          script: [
            (ctl) async => RunOk(
              jsonEncode({
                'finish': 'tool_calls',
                'text': '',
                'toolCalls': [
                  toolCall('queue_tracks', {
                    'trackIds': [1],
                  }),
                ],
                'provider': {'blob': 'x' * (300 * 1024)},
              }),
              pluginVersion: '3',
            ),
            replies('never asked'),
          ],
        );
        rig.env.toolEnv = fakeEnv(playbackWrite: pw);

        await rig.send('go');
        expect(rig.runner.runs, 1);
        expect(pw.queued, isEmpty);
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView?.card, ChatCardKind.tooLarge);
        expect(rig.errors, isEmpty);

        // Normal endTurn flattened away the auto-write skipped row and tool
        // calls, but kept the error(too_large) assistant row.
        final stored = await rig.store.messages(rig.conv.id, limit: 100);
        expect(stored.every((m) => m.providerJson == null), isTrue);
        expect(await rig.cards(), isEmpty);
        expect(stored.map((m) => m.message.role).toList(), [
          AiMessageRole.user,
          AiMessageRole.assistant,
        ]);
        expect(stored[1].message.state, AiMessageState.error);
        expect(stored[1].error, const AiStoredError.local('too_large'));
        expect(stored[1].message.parts, const [
          ErrorPart(code: 'too_large', kind: 'invalidResponse'),
        ]);

        // Before any retry, the UI rendering path produces the too-large
        // ErrorCard item (and no empty assistant text bubble).
        final items = chatItemsOf([for (final m in stored) m.message]);
        expect(items, hasLength(2));
        expect(items[0], isA<ChatUserItem>());
        expect(items[1], isA<ChatCardItem>());
        final cardRow = items[1].message;
        final errPart = cardRow.parts.whereType<ErrorPart>().single;
        final card = cardOfStoredError(code: errPart.code, kind: errPart.kind);
        expect(card.card, ChatCardKind.tooLarge);
        expect(card.action, ChatCardAction.newConversation);

        // Fresh driver: inspect reports error with the too-large card, and
        // retry starts no model round.
        final reloaded = rig.newDriver();
        await reloaded.inspect();
        expect(reloaded.turnState, TurnState.error);
        expect(reloaded.lastView?.card, ChatCardKind.tooLarge);

        await ((await reloaded.retry()) as DriverStarted).done;
        expect(rig.runner.runs, 1);
        expect(pw.queued, isEmpty);
        expect(reloaded.turnState, TurnState.error);
        expect(reloaded.lastView?.card, ChatCardKind.tooLarge);
        expect(rig.errors, isEmpty);
        await reloaded.dispose();
      },
    );

    test('reply exceeding both parts cap and blob cap with a call ends as '
        'too_large, blocks retry, and allows a new user message', () async {
      final pw = FakePlaybackWrite();
      rig = await Rig.create(
        permission: AiPermission.auto,
        tools: const [QueueTracksTool()],
        script: [
          (ctl) async => RunOk(
            jsonEncode({
              'finish': 'tool_calls',
              'text': 'a' * 1100000,
              'toolCalls': [
                toolCall('queue_tracks', {
                  'trackIds': [1],
                }),
              ],
              'provider': {'blob': 'x' * (300 * 1024)},
            }),
            pluginVersion: '3',
          ),
          replies('recovered'),
        ],
      );
      rig.env.toolEnv = fakeEnv(playbackWrite: pw);

      await rig.send('go');
      expect(rig.runner.runs, 1);
      expect(pw.queued, isEmpty);
      expect(await rig.cards(), isEmpty);
      expect(rig.driver.turnState, TurnState.error);
      expect(rig.driver.lastView?.card, ChatCardKind.tooLarge);
      expect(rig.driver.lastView?.action, ChatCardAction.newConversation);

      // Stored assistant row carries the standalone too_large ErrorPart and
      // maps directly to the too-large card (New conversation, no Retry).
      final stored = await rig.store.messages(rig.conv.id, limit: 100);
      expect(stored.map((m) => m.message.role).toList(), [
        AiMessageRole.user,
        AiMessageRole.assistant,
      ]);
      expect(stored[1].message.state, AiMessageState.error);
      expect(stored[1].error, const AiStoredError.local('too_large'));
      expect(stored[1].message.parts, const [
        ErrorPart(code: 'too_large', kind: 'invalidResponse'),
      ]);
      final items = chatItemsOf([for (final m in stored) m.message]);
      final cardRow = items.whereType<ChatCardItem>().single.message;
      final errPart = cardRow.parts.whereType<ErrorPart>().single;
      final card = cardOfStoredError(code: errPart.code, kind: errPart.kind);
      expect(card.card, ChatCardKind.tooLarge);
      expect(card.action, ChatCardAction.newConversation);

      // Fresh driver inspection sees error + too-large card; retry starts no
      // model round.
      final reloaded = rig.newDriver();
      await reloaded.inspect();
      expect(reloaded.turnState, TurnState.error);
      expect(reloaded.lastView?.card, ChatCardKind.tooLarge);
      expect(reloaded.lastView?.action, ChatCardAction.newConversation);

      await ((await reloaded.retry()) as DriverStarted).done;
      expect(rig.runner.runs, 1);
      expect(pw.queued, isEmpty);
      expect(reloaded.turnState, TurnState.error);
      expect(reloaded.lastView?.card, ChatCardKind.tooLarge);

      // A new user message starts a fresh turn and succeeds.
      await ((await reloaded.send([
        const TextPart('next'),
      ])) as DriverStarted).done;
      expect(rig.runner.runs, 2);
      expect(reloaded.turnState, TurnState.idle);
      final rows = await rig.rows();
      expect(rows.last.role, AiMessageRole.assistant);
      expect(rows.last.state, AiMessageState.complete);
      expect(rows.last.parts, const [TextPart('recovered')]);
      expect(rig.errors, isEmpty);
      await reloaded.dispose();
    });

    test(
      'conversation blob cap rollback ends as too_large and blocks retry',
      () async {
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [FakeTool('read_a')],
          limits: const ConversationStoreLimits(
            blobBytes: 100,
            conversationBlobBytes: 150,
          ),
          script: [
            (ctl) async => RunOk(
              jsonEncode({
                'finish': 'tool_calls',
                'text': 'r1',
                'toolCalls': [toolCall('read_a')],
                'provider': {'b': 'a' * 70},
              }),
              pluginVersion: '3',
            ),
            (ctl) async => RunOk(
              jsonEncode({
                'finish': 'stop',
                'text': 'r2',
                'toolCalls': const <Object>[],
                'provider': {'b': 'b' * 70},
              }),
              pluginVersion: '3',
            ),
            replies('after'),
          ],
        );

        await rig.send('go');
        expect(rig.runner.runs, 2);
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView?.card, ChatCardKind.tooLarge);
        expect(rig.driver.lastView?.action, ChatCardAction.newConversation);

        final reloaded = rig.newDriver();
        await reloaded.inspect();
        expect(reloaded.turnState, TurnState.error);
        expect(reloaded.lastView?.card, ChatCardKind.tooLarge);

        await ((await reloaded.retry()) as DriverStarted).done;
        expect(rig.runner.runs, 2);
        expect(reloaded.turnState, TurnState.error);
        expect(reloaded.lastView?.card, ChatCardKind.tooLarge);

        await ((await reloaded.send([
          const TextPart('next'),
        ])) as DriverStarted).done;
        expect(rig.runner.runs, 3);
        expect(reloaded.turnState, TurnState.idle);
        expect(rig.errors, isEmpty);
        await reloaded.dispose();
      },
    );
  });

  group('a new message', () {
    test('resolves the open cards of every earlier turn so they can be '
        'flattened', () async {
      rig = await Rig.create(script: [replies('fine')]);
      // Two turns whose cards were never answered.
      await rig.seedRound(['write_a'], confirm: true);
      await rig.seedRound(['write_b'], confirm: true);
      final firstTurn = (await rig.rows()).first.id;
      expect(await rig.store.flattenTurn(firstTurn), isFalse);

      await rig.send('never mind');

      final cards = await rig.cards();
      expect(cardStates(cards), ['write_a:skipped', 'write_b:skipped']);
      for (final c in cards) {
        expect(confirmOf(c)!.status, ConfirmStatus.deniedByNewMessage);
      }
      expect(await rig.store.flattenTurn(firstTurn), isTrue);
    });
  });

  test('retry after a reinstall keeps the item usage of the turn', () async {
    TurnItemUsage? seen;
    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [
        _write(
          'write_a',
          onRun: (_, _) async => ToolOutcome.ok(
            '{}',
            done: ToolDone(
              removed: [
                for (var i = 0; i < 45; i++)
                  TrackRefSnapshot(trackId: i, title: 't$i'),
              ],
            ),
          ),
        ),
        _write(
          'write_b',
          onRun: (_, env) async {
            seen = await env.turnUsage();
            return ToolOutcome.ok('{}');
          },
        ),
      ],
      script: [
        replies('', calls: [toolCall('write_a')]),
        (ctl) async => const RunFailed(RunFailReason.internal),
        replies('', calls: [toolCall('write_b')]),
        replies('end'),
      ],
    );
    await rig.send('go');
    expect(rig.driver.turnState, TurnState.error);

    // The plugin is reinstalled: the stored turn is flattened.
    expect(await rig.store.clearProviderBlobs(installId: 'plug'), 1);
    await ((await rig.driver.retry()) as DriverStarted).done;

    expect(seen, isNotNull);
    expect(seen!.removed, 45);
    expect(seen!.canRemove(6), isFalse);
  });

  group('stored error codes', () {
    Future<String> storedCode(Step failure) async {
      rig = await Rig.create(script: [failure]);
      await rig.send('go');
      final assistant = (await rig.rows())
          .where((m) => m.role == AiMessageRole.assistant)
          .single;
      return assistant.parts.whereType<ErrorPart>().single.code;
    }

    test('a failing network is stored as network', () async {
      final code = await storedCode(
        (ctl) async => const RunFailed(
          RunFailReason.internal,
          fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
        ),
      );
      expect(code, 'network');
    });

    test('a busy turn is stored as its own card', () async {
      final code = await storedCode((ctl) async => const RunBusy());
      expect(code, 'previous_turn_busy');
    });

    test('an unreadable plugin is stored as its own card', () async {
      final code = await storedCode(
        (ctl) async =>
            const RunUnavailable(RunUnavailableReason.packageUnreadable),
      );
      expect(code, 'plugin_broken');
    });

    test('a blocked host is stored as host_not_allowed', () async {
      final code = await storedCode(
        (ctl) async => const RunFailed(
          RunFailReason.internal,
          fetchFailure: FetchFailureInfo(kind: FetchFailureKind.blockedHost),
        ),
      );
      expect(code, 'host_not_allowed');
    });

    test('a timeout reloads as the timeout card', () async {
      final code = await storedCode(
        (ctl) async => const RunFailed(RunFailReason.timeout),
      );
      expect(
        cardOfStoredError(code: code, kind: 'server').card,
        ChatCardKind.timeout,
      );
    });

    test('a plugin error reloads as the plugin error card', () async {
      final code = await storedCode(
        (ctl) async => const RunFailed(RunFailReason.internal),
      );
      expect(
        cardOfStoredError(code: code, kind: 'server').card,
        ChatCardKind.pluginError,
      );
    });
  });

  test('a tool outside the skill\'s list is stored skipped and never runs, '
      'also after a restart', () async {
    rig = await Rig.create(
      permission: AiPermission.auto,
      script: [
        replies('', calls: [toolCall('write_a')]),
        replies('after'),
      ],
    );
    // Stop right after the reply is committed, before any tool runs.
    rig.env.onPlugin = () async {
      if ((await rig.cards()).isNotEmpty) throw StateError('crash');
    };
    final start = await rig.driver.send(const [
      SkillPart(
        source: SkillSource.user,
        id: '1',
        name: 'Reader',
        tools: ['read_a'],
      ),
      TextPart('go'),
    ]);
    await (start as DriverStarted).done;

    rig.env.onPlugin = null;
    final restarted = rig.newDriver();
    await ((await restarted.retry()) as DriverStarted).done;

    final card = (await rig.cards()).single;
    expect(card.state, AiMessageState.skipped);
    expect(resultText(card), 'not run: unknown tool');
    expect(rig.tool('write_a').runs, isEmpty);
    expect(rig.runner.runs, 2);
    for (final request in rig.runner.requests) {
      expect(
        [for (final t in request.input['tools']! as List) (t as Map)['name']],
        ['read_a'],
      );
    }
    await restarted.dispose();
  });

  test('an unreadable skill offers no tool and runs none', () async {
    rig = await Rig.create(
      permission: AiPermission.auto,
      script: [
        replies('', calls: [toolCall('write_a')]),
        replies('after'),
      ],
    );
    final start = await rig.driver.send(const [
      UnknownPart({'t': 'skill'}),
      TextPart('go'),
    ]);
    await (start as DriverStarted).done;

    expect((await rig.cards()).single.state, AiMessageState.skipped);
    expect(rig.tool('write_a').runs, isEmpty);
    for (final request in rig.runner.requests) {
      expect(request.input['tools'] ?? const [], isEmpty);
    }
  });

  group('stored refusals and ask-mode write gate', () {
    test('09-R01: ask-mode write refused at preview stays error and never runs '
        'even if the track becomes visible before sibling approval', () async {
      final remoteIds = <int>{};
      final playbackWrite = FakePlaybackWrite();
      rig = await Rig.create(
        permission: AiPermission.ask,
        tools: const [QueueTracksTool()],
        script: [
          replies(
            '',
            calls: [
              toolCall('queue_tracks', {
                'trackIds': [1],
              }),
              toolCall('queue_tracks', {
                'trackIds': [99],
              }),
            ],
          ),
          replies('done'),
        ],
      );
      rig.env.toolEnv = fakeEnv(
        library: FakeLibrary(trackCount: 1, remoteIds: remoteIds),
        playbackWrite: playbackWrite,
      );

      await rig.send('queue both');
      expect(rig.driver.turnState, TurnState.awaitingConfirm);
      final before = await rig.cards();
      expect(cardStates(before), [
        'queue_tracks:pending',
        'queue_tracks:error',
      ]);
      expect(
        resultText(before[1]),
        contains('none of the ids is a song in the library: 99'),
      );
      expect(playbackWrite.queued, isEmpty);

      // Library changes while the first card waits for the user.
      remoteIds.add(99);
      expect(
        await rig.driver.allow(callOf(before[0])!.id),
        CardAnswer.accepted,
      );
      await rig.driver.inFlight;

      expect(playbackWrite.queued, hasLength(1));
      expect(playbackWrite.queued.single.ids, [1]);
      expect(cardStates(await rig.cards()), [
        'queue_tracks:done',
        'queue_tracks:error',
      ]);
      expect(rig.runner.runs, 2);
      expect(rig.errors, isEmpty);
    });

    test('09-R02: model without tools refuses registry read and ask-mode write '
        'at commit without running ports', () async {
      final playback = _CountingPlayback();
      final playbackWrite = FakePlaybackWrite();
      rig = await Rig.create(
        permission: AiPermission.ask,
        tools: const [GetNowPlayingTool(), QueueTracksTool()],
        script: [
          replies(
            '',
            calls: [
              toolCall('get_now_playing'),
              toolCall('queue_tracks', {
                'trackIds': [1],
              }),
            ],
          ),
          replies('ok'),
        ],
      );
      rig.env.installed = pluginOf(tools: false);
      rig.env.toolEnv = fakeEnv(
        library: FakeLibrary(trackCount: 1),
        playback: playback,
        playbackWrite: playbackWrite,
      );

      await rig.send('play');

      final cards = await rig.cards();
      expect(cardStates(cards), [
        'get_now_playing:skipped',
        'queue_tracks:skipped',
      ]);
      expect(resultText(cards[0]), 'not run: unknown tool');
      expect(resultText(cards[1]), 'not run: unknown tool');
      expect(confirmOf(cards[1]), isNull);
      expect(playback.nowPlayingCalls, 0);
      expect(playbackWrite.queued, isEmpty);
      expect(rig.runner.runs, 2);
      expect(rig.driver.turnState, TurnState.idle);
    });

    test(
      'final-round call stored as skipped does not run if maxRounds is raised '
      'before retry',
      () async {
        rig = await Rig.create(
          permission: AiPermission.auto,
          script: [
            replies('', calls: [toolCall('read_a')]),
            replies('after'),
          ],
        );
        // maxRounds: 0 makes round 1 a final round (no tools offered).
        rig.env.current = const LoopSettings(maxRounds: 0);
        // Simulate a stop/crash right after completeRound commits round 1,
        // before the next pump step executes any tool rows.
        var crashHookFired = 0;
        rig.env.onPlugin = () async {
          if ((await rig.cards()).isNotEmpty) {
            crashHookFired++;
            throw StateError('crash right after commit');
          }
        };

        await rig.send('go');
        expect(crashHookFired, 1);
        expect(rig.errors, hasLength(1));
        final stored = (await rig.cards()).single;
        expect(stored.state, AiMessageState.skipped);
        expect(resultText(stored), contains('tools are not available'));

        rig.env.onPlugin = null;
        rig.env.current = const LoopSettings(maxRounds: 6);
        final restarted = rig.newDriver();
        await ((await restarted.retry()) as DriverStarted).done;

        final after = (await rig.cards()).single;
        expect(after.state, AiMessageState.skipped);
        expect(resultText(after), contains('tools are not available'));
        expect(rig.tool('read_a').runs, isEmpty);
        expect(rig.runner.runs, 2);
        expect(rig.errors, hasLength(1));
        await restarted.dispose();
      },
    );

    test('limit in ask mode: remove_from_queue over 50 stores error+limit, '
        'skips later calls, and ends the turn with the limit card', () async {
      rig = await Rig.create(
        permission: AiPermission.ask,
        tools: [const RemoveFromQueueTool(), FakeTool('read_a')],
        script: [
          replies(
            '',
            calls: [
              toolCall('remove_from_queue', {
                'entryIds': [for (var i = 1; i <= 51; i++) i],
              }),
              toolCall('read_a'),
            ],
          ),
          replies('never'),
        ],
      );

      await rig.send('clear queue');

      final cards = await rig.cards();
      expect(cardStates(cards), ['remove_from_queue:error', 'read_a:skipped']);
      expect(
        cards[0].parts.whereType<ErrorPart>().single.code,
        limitReachedCode,
      );
      expect(
        (await rig.store.message(cards[0].id))!.error,
        const AiStoredError.local(limitReachedCode),
      );
      expect(resultText(cards[0]), contains('limit reached'));
      expect(resultText(cards[1]), limitSkippedText);
      expect(rig.tool('read_a').runs, isEmpty);
      expect(rig.driver.turnState, TurnState.error);
      expect(rig.driver.lastView?.card, ChatCardKind.limitReached);
      expect(rig.runner.runs, 1);
      expect(rig.errors, isEmpty);
    });

    test(
      'ask-mode write preview sees earlier rounds turnUsage and hits limit',
      () async {
        final playbackWrite = FakePlaybackWrite()
          ..entries = [
            for (var i = 1; i <= 55; i++) QueueEntryRef(entryId: i, trackId: i),
          ];
        rig = await Rig.create(
          permission: AiPermission.ask,
          tools: const [RemoveFromQueueTool()],
          script: [
            replies(
              '',
              calls: [
                toolCall('remove_from_queue', {
                  'entryIds': [for (var i = 1; i <= 45; i++) i],
                }),
              ],
            ),
            replies(
              '',
              calls: [
                toolCall('remove_from_queue', {
                  'entryIds': [for (var i = 46; i <= 51; i++) i],
                }),
              ],
            ),
            replies('never'),
          ],
        );
        rig.env.toolEnv = fakeEnv(playbackWrite: playbackWrite);

        await rig.send('trim queue');
        final first = (await rig.cards()).single;
        expect(first.state, AiMessageState.pending);
        expect(await rig.driver.allow(callOf(first)!.id), CardAnswer.accepted);
        await rig.driver.inFlight;

        final cards = await rig.cards();
        expect(cardStates(cards), [
          'remove_from_queue:done',
          'remove_from_queue:error',
        ]);
        expect(confirmOf(cards[1]), isNull);
        expect(
          cards[1].parts.whereType<ErrorPart>().single.code,
          limitReachedCode,
        );
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView?.card, ChatCardKind.limitReached);
        expect(rig.runner.runs, 2);
      },
    );

    test(
      'legacy allowed read row is refused when the current model has no tools',
      () async {
        final playback = _CountingPlayback();
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: const [GetNowPlayingTool()],
          script: [replies('after')],
        );
        rig.env.installed = pluginOf(tools: false);
        rig.env.toolEnv = fakeEnv(playback: playback);
        await rig.seedRound(['get_now_playing']);

        await ((await rig.driver.retry()) as DriverStarted).done;

        final card = (await rig.cards()).single;
        expect(card.state, AiMessageState.skipped);
        expect(
          resultText(card),
          notAllowedNowText(ExecRefusal.toolsUnsupported),
        );
        expect(playback.nowPlayingCalls, 0);
        expect(rig.runner.runs, 1);
        expect(rig.errors, isEmpty);
      },
    );

    test(
      'limit in ask mode skips earlier open drafts of the same round',
      () async {
        rig = await Rig.create(
          permission: AiPermission.ask,
          tools: [
            FakeTool('read_a'),
            _write('write_a'),
            const RemoveFromQueueTool(),
          ],
          script: [
            replies(
              '',
              calls: [
                toolCall('read_a'),
                toolCall('write_a'),
                toolCall('remove_from_queue', {
                  'entryIds': [for (var i = 1; i <= 51; i++) i],
                }),
              ],
            ),
            replies('never'),
          ],
        );

        await rig.send('clear queue');

        final cards = await rig.cards();
        expect(cardStates(cards), [
          'read_a:skipped',
          'write_a:skipped',
          'remove_from_queue:error',
        ]);
        expect(resultText(cards[0]), limitSkippedText);
        expect(resultText(cards[1]), limitSkippedText);
        expect(confirmOf(cards[1]), isNull);
        expect(
          cards[2].parts.whereType<ErrorPart>().single.code,
          limitReachedCode,
        );
        expect(
          (await rig.store.message(cards[2].id))!.error,
          const AiStoredError.local(limitReachedCode),
        );
        expect(await rig.store.openToolCards(rig.conv.id), isEmpty);
        expect(rig.tool('read_a').runs, isEmpty);
        expect(rig.tool('write_a').runs, isEmpty);
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView?.card, ChatCardKind.limitReached);
        expect(rig.runner.runs, 1);
        expect(rig.errors, isEmpty);
      },
    );

    test(
      'preview-limit reply still stamps the plugin version that ran it',
      () async {
        rig = await Rig.create(
          permission: AiPermission.ask,
          tools: const [RemoveFromQueueTool()],
          script: [
            (ctl) async => RunOk(
              replyJson(
                '',
                calls: [
                  toolCall('remove_from_queue', {
                    'entryIds': [for (var i = 1; i <= 51; i++) i],
                  }),
                ],
              ),
              pluginVersion: '4',
            ),
          ],
        );

        await rig.send('clear queue');

        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView?.card, ChatCardKind.limitReached);
        final assistant = (await rig.rows()).firstWhere(
          (m) => m.role == AiMessageRole.assistant,
        );
        expect(assistant.state, AiMessageState.complete);
        expect(assistant.pluginVersion, 4);
        expect(rig.errors, isEmpty);
      },
    );

    test(
      'a turn ended by a preview limit stays ended on reload, flattening and '
      'retry; a new user message runs normally',
      () async {
        rig = await Rig.create(
          permission: AiPermission.ask,
          tools: [const RemoveFromQueueTool(), FakeTool('read_a')],
          script: [
            replies(
              '',
              calls: [
                toolCall('remove_from_queue', {
                  'entryIds': [for (var i = 1; i <= 51; i++) i],
                }),
                toolCall('read_a'),
              ],
            ),
            replies('next turn ok'),
          ],
        );

        await rig.send('clear queue');
        expect(rig.runner.runs, 1);
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView?.card, ChatCardKind.limitReached);

        // Fresh driver inspects and retries: stays error + limit card, zero
        // model rounds and zero tool calls.
        final reloaded = rig.newDriver();
        expect(
          await reloaded.inspect(),
          isA<Done>().having((d) => d.limitReached, 'limitReached', isTrue),
        );
        expect(reloaded.turnState, TurnState.error);
        expect(reloaded.lastView?.card, ChatCardKind.limitReached);
        await ((await reloaded.retry()) as DriverStarted).done;
        expect(rig.runner.runs, 1);
        expect(rig.tool('read_a').runs, isEmpty);
        expect(reloaded.turnState, TurnState.error);
        expect(reloaded.lastView?.card, ChatCardKind.limitReached);
        await reloaded.dispose();

        // Also after flattening (the calls-only assistant row is deleted).
        final turnId = (await rig.rows()).first.id;
        expect(await rig.store.flattenTurn(turnId), isTrue);
        expect(
          (await rig.rows()).where((m) => m.role == AiMessageRole.assistant),
          isEmpty,
        );

        final afterFlatten = rig.newDriver();
        expect(
          await afterFlatten.inspect(),
          isA<Done>().having((d) => d.limitReached, 'limitReached', isTrue),
        );
        expect(afterFlatten.turnState, TurnState.error);
        expect(afterFlatten.lastView?.card, ChatCardKind.limitReached);
        await ((await afterFlatten.retry()) as DriverStarted).done;
        expect(rig.runner.runs, 1);
        expect(rig.tool('read_a').runs, isEmpty);

        // A new user message starts a new turn normally.
        final next = await afterFlatten.send([const TextPart('try again')]);
        await (next as DriverStarted).done;
        expect(rig.runner.runs, 2);
        expect(afterFlatten.turnState, TurnState.idle);
        expect(rig.errors, isEmpty);
        await afterFlatten.dispose();
      },
    );

    test(
      'a turn ended by a runtime limit stays ended on reload and retry; a new '
      'user message runs normally',
      () async {
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [const RemoveFromQueueTool(), FakeTool('read_a')],
          script: [
            replies(
              '',
              calls: [
                toolCall('remove_from_queue', {
                  'entryIds': [for (var i = 1; i <= 51; i++) i],
                }),
                toolCall('read_a'),
              ],
            ),
            replies('next turn ok'),
          ],
        );

        await rig.send('clear queue');
        expect(rig.runner.runs, 1);
        expect(rig.tool('read_a').runs, isEmpty);
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView?.card, ChatCardKind.limitReached);

        final reloaded = rig.newDriver();
        expect(
          await reloaded.inspect(),
          isA<Done>().having((d) => d.limitReached, 'limitReached', isTrue),
        );
        expect(reloaded.turnState, TurnState.error);
        expect(reloaded.lastView?.card, ChatCardKind.limitReached);
        await ((await reloaded.retry()) as DriverStarted).done;
        expect(rig.runner.runs, 1);
        expect(rig.tool('read_a').runs, isEmpty);
        expect(reloaded.turnState, TurnState.error);
        expect(reloaded.lastView?.card, ChatCardKind.limitReached);

        final next = await reloaded.send([const TextPart('another')]);
        await (next as DriverStarted).done;
        expect(rig.runner.runs, 2);
        expect(reloaded.turnState, TurnState.idle);
        expect(rig.errors, isEmpty);
        await reloaded.dispose();
      },
    );
  });

  group('failed skip and failed transition safety (09-R12)', () {
    test(
      'store throwing on first sibling skip after write timeout stops batch in '
      'error and a second driver retry never runs the sibling',
      () async {
        final pw = FakePlaybackWrite();
        final gate = Completer<void>();
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: const [QueueTracksTool()],
          script: [
            replies(
              '',
              calls: [
                toolCall('queue_tracks', {
                  'trackIds': [1],
                }),
                toolCall('queue_tracks', {
                  'trackIds': [2],
                }),
                toolCall('queue_tracks', {
                  'trackIds': [3],
                }),
              ],
            ),
            replies('never'),
          ],
        );
        rig.env.toolEnv = fakeEnv(
          library: _HangingPlayableLibrary(gate),
          playbackWrite: pw,
        );
        final failStore = _FailTransitionStore(
          rig.store,
          failFrom: AiMessageState.allowed,
          failTo: AiMessageState.skipped,
        );
        await rig.driver.dispose();
        rig.driver = LoopDriver(
          conversationId: rig.conv.id,
          store: failStore,
          runner: rig.runner,
          env: rig.env,
          now: () => rig.clock(),
          toolTimeout: const Duration(milliseconds: 50),
          writeGrace: const Duration(milliseconds: 50),
          newBoundary: () => 'kfixedbound',
          onInternalError: (e, s) => rig.errors.add(e),
        );

        await rig.send('go');

        expect(failStore.thrown, 1);
        expect(rig.errors, hasLength(1));
        expect(rig.driver.turnState, TurnState.error);
        expect(pw.queued, isEmpty);
        expect(cardStates(await rig.cards()), [
          'queue_tracks:unknown',
          'queue_tracks:allowed',
          'queue_tracks:allowed',
        ]);

        // Second driver retries with a healthy library and store: the siblings
        // that failed to skip must be skipped first and NEVER run.
        rig.env.toolEnv = fakeEnv(playbackWrite: pw);
        final second = rig.newDriver();
        await ((await second.retry()) as DriverStarted).done;

        expect(pw.queued, isEmpty);
        expect(cardStates(await rig.cards()), [
          'queue_tracks:unknown',
          'queue_tracks:skipped',
          'queue_tracks:skipped',
        ]);
        expect(resultText((await rig.cards())[1]), writeStillRunningText);
        expect(resultText((await rig.cards())[2]), writeStillRunningText);
        expect(rig.runner.runs, 1);
        expect(second.turnState, TurnState.idle);
        await second.dispose();
      },
    );

    test(
      'store throwing on sibling skip after runtime limit stops batch in error '
      'and a second driver retry skips the sibling without running it',
      () async {
        final pw = FakePlaybackWrite();
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: const [RemoveFromQueueTool(), QueueTracksTool()],
          script: [
            replies(
              '',
              calls: [
                toolCall('remove_from_queue', {
                  'entryIds': [for (var i = 1; i <= 51; i++) i],
                }),
                toolCall('queue_tracks', {
                  'trackIds': [1],
                }),
              ],
            ),
            replies('never'),
          ],
        );
        rig.env.toolEnv = fakeEnv(playbackWrite: pw);
        final failStore = _FailTransitionStore(
          rig.store,
          failFrom: AiMessageState.allowed,
          failTo: AiMessageState.skipped,
        );
        await rig.driver.dispose();
        rig.driver = LoopDriver(
          conversationId: rig.conv.id,
          store: failStore,
          runner: rig.runner,
          env: rig.env,
          now: () => rig.clock(),
          newBoundary: () => 'kfixedbound',
          onInternalError: (e, s) => rig.errors.add(e),
        );

        await rig.send('go');

        expect(failStore.thrown, 1);
        expect(rig.driver.turnState, TurnState.error);
        expect(pw.queued, isEmpty);
        expect(cardStates(await rig.cards()), [
          'remove_from_queue:error',
          'queue_tracks:allowed',
        ]);

        final second = rig.newDriver();
        await ((await second.retry()) as DriverStarted).done;

        expect(pw.queued, isEmpty);
        expect(cardStates(await rig.cards()), [
          'remove_from_queue:error',
          'queue_tracks:skipped',
        ]);
        expect(resultText((await rig.cards())[1]), limitSkippedText);
        expect(rig.runner.runs, 1);
        expect(second.turnState, TurnState.error);
        expect(second.lastView?.card, ChatCardKind.limitReached);
        await second.dispose();
      },
    );

    test('store throwing on result transition stops batch in error without '
        'running later siblings', () async {
      final pw = FakePlaybackWrite();
      rig = await Rig.create(
        permission: AiPermission.auto,
        tools: [FakeTool('read_a'), const QueueTracksTool()],
        script: [
          replies(
            '',
            calls: [
              toolCall('read_a'),
              toolCall('queue_tracks', {
                'trackIds': [1],
              }),
            ],
          ),
          replies('never'),
        ],
      );
      rig.env.toolEnv = fakeEnv(playbackWrite: pw);
      final failStore = _FailTransitionStore(
        rig.store,
        failFrom: AiMessageState.running,
        failTo: AiMessageState.done,
      );
      await rig.driver.dispose();
      rig.driver = LoopDriver(
        conversationId: rig.conv.id,
        store: failStore,
        runner: rig.runner,
        env: rig.env,
        now: () => rig.clock(),
        newBoundary: () => 'kfixedbound',
        onInternalError: (e, s) => rig.errors.add(e),
      );

      await rig.send('go');

      expect(failStore.thrown, 1);
      expect(rig.driver.turnState, TurnState.error);
      expect(pw.queued, isEmpty);
      expect(cardStates(await rig.cards()), [
        'read_a:running',
        'queue_tracks:allowed',
      ]);
      expect(rig.runner.runs, 1);
    });

    test(
      'Stop between calls in auto mode with a failing sibling skip never runs '
      'the sibling on a fresh driver retry',
      () async {
        final readStarted = Completer<void>();
        final readGate = Completer<void>();
        final pw = FakePlaybackWrite();
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [
            FakeTool(
              'read_a',
              onRun: (_, _) async {
                readStarted.complete();
                await readGate.future;
                return const ToolOutcome.ok('ok');
              },
            ),
            const QueueTracksTool(),
          ],
          script: [
            replies(
              '',
              calls: [
                toolCall('read_a'),
                toolCall('queue_tracks', {
                  'trackIds': [1],
                }),
                toolCall('queue_tracks', {
                  'trackIds': [2],
                }),
              ],
            ),
            replies('never'),
          ],
        );
        rig.env.toolEnv = fakeEnv(playbackWrite: pw);
        final failStore = _FailTransitionStore(
          rig.store,
          failFrom: AiMessageState.allowed,
          failTo: AiMessageState.skipped,
          skipFirst: 1,
          failAll: true,
        );
        await rig.driver.dispose();
        rig.driver = LoopDriver(
          conversationId: rig.conv.id,
          store: failStore,
          runner: rig.runner,
          env: rig.env,
          now: () => rig.clock(),
          newBoundary: () => 'kfixedbound',
          onInternalError: (e, s) => rig.errors.add(e),
        );

        final started = await rig.driver.send([const TextPart('go')]);
        await readStarted.future;
        final stopping = rig.driver.stop();
        readGate.complete();
        await stopping;
        await (started as DriverStarted).done;

        expect(failStore.thrown, greaterThanOrEqualTo(1));
        expect(pw.queued, isEmpty);
        final beforeRetry = await rig.cards();
        expect(cardStates(beforeRetry), [
          'read_a:done',
          'queue_tracks:skipped',
          'queue_tracks:allowed',
        ]);
        expect(confirmOf(beforeRetry[1]), isNull);
        expect(
          beforeRetry[1].parts.whereType<ErrorPart>().single,
          const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
        );

        // Fresh driver retries with a healthy store: the left-over allowed
        // sibling must be skipped, NEVER executed.
        final second = rig.newDriver();
        await ((await second.retry()) as DriverStarted).done;

        expect(pw.queued, isEmpty);
        final afterRetry = await rig.cards();
        expect(cardStates(afterRetry), [
          'read_a:done',
          'queue_tracks:skipped',
          'queue_tracks:skipped',
        ]);
        expect(resultText(afterRetry[2]), stoppedByUserText);
        expect(rig.runner.runs, 1);
        expect(second.turnState, TurnState.idle);
        await second.dispose();
      },
    );

    for (final sweepFirst in [false, true]) {
      test('CX-1a: failing running->error on runtime limit skips sibling as '
          'interrupted on retry and asks model (sweep=$sweepFirst)', () async {
        final pw = FakePlaybackWrite();
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: const [RemoveFromQueueTool(), QueueTracksTool()],
          script: [
            replies(
              '',
              calls: [
                toolCall('remove_from_queue', {
                  'entryIds': [for (var i = 1; i <= 51; i++) i],
                }),
                toolCall('queue_tracks', {
                  'trackIds': [1],
                }),
              ],
            ),
            replies('recovered'),
          ],
        );
        rig.env.toolEnv = fakeEnv(playbackWrite: pw);
        final failStore = _FailTransitionStore(
          rig.store,
          failFrom: AiMessageState.running,
          failTo: AiMessageState.error,
        );
        await rig.driver.dispose();
        rig.driver = LoopDriver(
          conversationId: rig.conv.id,
          store: failStore,
          runner: rig.runner,
          env: rig.env,
          now: () => rig.clock(),
          newBoundary: () => 'kfixedbound',
          onInternalError: (e, s) => rig.errors.add(e),
        );

        await rig.send('go');
        expect(failStore.thrown, 1);
        expect(cardStates(await rig.cards()), [
          'remove_from_queue:running',
          'queue_tracks:allowed',
        ]);

        if (sweepFirst) {
          expect((await rig.store.sweepAfterCrash()).unknown, 1);
        }

        final second = rig.newDriver();
        await ((await second.retry()) as DriverStarted).done;

        expect(pw.queued, isEmpty);
        final after = await rig.cards();
        expect(cardStates(after), [
          'remove_from_queue:unknown',
          'queue_tracks:skipped',
        ]);
        expect(resultText(after[1]), interruptedSkippedText);
        expect(rig.runner.runs, 2);
        final input = rig.runner.requests.last.input.toString();
        expect(input, contains('The result is unknown'));
        expect(input, contains(interruptedSkippedText));
        expect(second.turnState, TurnState.idle);
        await second.dispose();
      });

      test(
        'CX-1b: failing running->unknown on still-running timeout skips '
        'sibling as interrupted on retry and asks model (sweep=$sweepFirst)',
        () async {
          final pw = FakePlaybackWrite();
          final gate = Completer<void>();
          rig = await Rig.create(
            permission: AiPermission.auto,
            tools: const [QueueTracksTool()],
            script: [
              replies(
                '',
                calls: [
                  toolCall('queue_tracks', {
                    'trackIds': [1],
                  }),
                  toolCall('queue_tracks', {
                    'trackIds': [2],
                  }),
                ],
              ),
              replies('recovered'),
            ],
          );
          rig.env.toolEnv = fakeEnv(
            library: _HangingPlayableLibrary(gate),
            playbackWrite: pw,
          );
          final failStore = _FailTransitionStore(
            rig.store,
            failFrom: AiMessageState.running,
            failTo: AiMessageState.unknown,
          );
          await rig.driver.dispose();
          rig.driver = LoopDriver(
            conversationId: rig.conv.id,
            store: failStore,
            runner: rig.runner,
            env: rig.env,
            now: () => rig.clock(),
            toolTimeout: const Duration(milliseconds: 50),
            writeGrace: const Duration(milliseconds: 50),
            newBoundary: () => 'kfixedbound',
            onInternalError: (e, s) => rig.errors.add(e),
          );

          await rig.send('go');
          expect(failStore.thrown, 1);
          expect(cardStates(await rig.cards()), [
            'queue_tracks:running',
            'queue_tracks:allowed',
          ]);

          if (sweepFirst) {
            expect((await rig.store.sweepAfterCrash()).unknown, 1);
          }

          rig.env.toolEnv = fakeEnv(playbackWrite: pw);
          final second = rig.newDriver();
          await ((await second.retry()) as DriverStarted).done;

          expect(pw.queued, isEmpty);
          final after = await rig.cards();
          expect(cardStates(after), [
            'queue_tracks:unknown',
            'queue_tracks:skipped',
          ]);
          expect(resultText(after[1]), interruptedSkippedText);
          expect(rig.runner.runs, 2);
          await second.dispose();
        },
      );
    }

    for (final sweepFirst in [false, true]) {
      test('CX-1c: failing running->done after grace OK skips sibling as '
          'interrupted on retry and asks model (sweep=$sweepFirst)', () async {
        final pending = Completer<ToolOutcome>();
        bool Function()? cancelled;
        final sibling = _write('write_b');
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [
            _LateErrorWriteTool(pending, onStart: (c) => cancelled = c),
            sibling,
          ],
          script: [
            replies('', calls: [toolCall('late_write'), toolCall('write_b')]),
            replies('recovered'),
          ],
        );
        final failStore = _FailTransitionStore(
          rig.store,
          failFrom: AiMessageState.running,
          failTo: AiMessageState.done,
        );
        await rig.driver.dispose();
        rig.driver = LoopDriver(
          conversationId: rig.conv.id,
          store: failStore,
          runner: rig.runner,
          env: rig.env,
          now: () => rig.clock(),
          toolTimeout: const Duration(milliseconds: 50),
          writeGrace: const Duration(seconds: 2),
          newBoundary: () => 'kfixedbound',
          onInternalError: (e, s) => rig.errors.add(e),
        );

        final started = await rig.driver.send([const TextPart('go')]);
        await until(() => cancelled != null && cancelled!(), what: 'timeout');
        pending.complete(const ToolOutcome.ok('{}'));
        await (started as DriverStarted).done;

        expect(failStore.thrown, 1);
        expect(cardStates(await rig.cards()), [
          'late_write:running',
          'write_b:allowed',
        ]);

        if (sweepFirst) {
          expect((await rig.store.sweepAfterCrash()).unknown, 1);
        }

        final second = rig.newDriver();
        await ((await second.retry()) as DriverStarted).done;

        expect(sibling.runs, isEmpty);
        final after = await rig.cards();
        expect(cardStates(after), ['late_write:unknown', 'write_b:skipped']);
        expect(resultText(after[1]), interruptedSkippedText);
        expect(rig.runner.runs, 2);
        await second.dispose();
      });

      test('CX-1d: failing running->done after Stop skips sibling as '
          'interrupted on retry and asks model (sweep=$sweepFirst)', () async {
        final startedGate = Completer<void>();
        final finishGate = Completer<void>();
        final sibling = _write('write_b');
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [
            _write(
              'write_a',
              onRun: (_, _) async {
                startedGate.complete();
                await finishGate.future;
                return const ToolOutcome.ok('{}');
              },
            ),
            sibling,
          ],
          script: [
            replies('', calls: [toolCall('write_a'), toolCall('write_b')]),
            replies('recovered'),
          ],
        );
        final failStore = _FailTransitionStore(
          rig.store,
          failFrom: AiMessageState.running,
          failTo: AiMessageState.done,
          alsoFailSkip: true,
        );
        await rig.driver.dispose();
        rig.driver = LoopDriver(
          conversationId: rig.conv.id,
          store: failStore,
          runner: rig.runner,
          env: rig.env,
          now: () => rig.clock(),
          newBoundary: () => 'kfixedbound',
          onInternalError: (e, s) => rig.errors.add(e),
        );

        final started = await rig.driver.send([const TextPart('go')]);
        await startedGate.future;
        final stopping = rig.driver.stop();
        finishGate.complete();
        await stopping;
        await (started as DriverStarted).done;

        expect(cardStates(await rig.cards()), [
          'write_a:running',
          'write_b:allowed',
        ]);

        if (sweepFirst) {
          expect((await rig.store.sweepAfterCrash()).unknown, 1);
        }

        final second = rig.newDriver();
        await ((await second.retry()) as DriverStarted).done;

        expect(sibling.runs, isEmpty);
        final after = await rig.cards();
        expect(cardStates(after), ['write_a:unknown', 'write_b:skipped']);
        expect(resultText(after[1]), interruptedSkippedText);
        expect(rig.runner.runs, 2);
        await second.dispose();
      });

      test('CX-1 barrier triggered via allow() on a pending card after a '
          'failing result transition skips with reason interrupted and halts '
          'without a model call (sweep=$sweepFirst)', () async {
        final sibling = _write('write_b');
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [_write('write_a'), sibling],
          script: [
            replies('', calls: [toolCall('write_a')]),
            replies('never'),
          ],
        );
        final failStore = _FailTransitionStore(
          rig.store,
          failFrom: AiMessageState.running,
          failTo: AiMessageState.done,
        );
        await rig.driver.dispose();
        rig.driver = LoopDriver(
          conversationId: rig.conv.id,
          store: failStore,
          runner: rig.runner,
          env: rig.env,
          now: () => rig.clock(),
          newBoundary: () => 'kfixedbound',
          onInternalError: (e, s) => rig.errors.add(e),
        );

        await rig.send('go');
        expect(failStore.thrown, 1);
        expect(cardStates(await rig.cards()), ['write_a:running']);

        // Add a pending sibling card to the same round so allow() exercises
        // the barrier path against the failing-store-produced row.
        final pendingCall = ToolCallPart.parsed(
          id: 't1-r1-1',
          name: 'write_b',
          args: const {},
        );
        await rig.store.append(
          NewAiMessage(
            conversationId: rig.conv.id,
            role: AiMessageRole.tool,
            state: AiMessageState.pending,
            parts: [
              pendingCall,
              ConfirmPart(
                callId: pendingCall.id,
                status: ConfirmStatus.pending,
              ),
            ],
          ),
        );
        if (sweepFirst) {
          expect((await rig.store.sweepAfterCrash()).unknown, 1);
        }

        final second = rig.newDriver();
        expect(await second.allow(pendingCall.id), CardAnswer.accepted);
        await second.inFlight;

        expect(sibling.runs, isEmpty);
        final after = await rig.cards();
        expect(cardStates(after), ['write_a:unknown', 'write_b:skipped']);
        expect(resultText(after[1]), interruptedSkippedText);
        expect(confirmOf(after[1])?.reason, 'interrupted');
        expect(rig.runner.runs, 1);
        expect(second.turnState, TurnState.idle);
        await second.dispose();
      });

      test('CX-1f: real oversize result transition from running leaves error '
          'without result and retry skips sibling as interrupted '
          '(sweep=$sweepFirst)', () async {
        final sibling = _write('write_b');
        rig = await Rig.create(
          permission: AiPermission.auto,
          limits: const ConversationStoreLimits(partsJsonBytes: 512),
          tools: [
            FakeTool(
              'read_a',
              onRun: (_, _) async => ToolOutcome.ok('x' * 800),
            ),
            sibling,
          ],
          script: [
            replies('', calls: [toolCall('read_a'), toolCall('write_b')]),
            replies('recovered'),
          ],
        );

        await rig.send('go');

        expect(rig.driver.turnState, TurnState.error);
        expect(sibling.runs, isEmpty);
        final before = await rig.cards();
        expect(cardStates(before), ['read_a:error', 'write_b:allowed']);
        expect(resultTextOf(before[0]), isNull);

        if (sweepFirst) {
          expect((await rig.store.sweepAfterCrash()).unknown, 0);
        }

        final second = rig.newDriver();
        await ((await second.retry()) as DriverStarted).done;

        expect(sibling.runs, isEmpty);
        final after = await rig.cards();
        expect(cardStates(after), ['read_a:error', 'write_b:skipped']);
        expect(resultText(after[1]), interruptedSkippedText);
        expect(rig.runner.runs, 2);
        final input = rig.runner.requests.last.input.toString();
        expect(input, contains('The result is unknown'));
        expect(input, isNot(contains('The tool failed')));
        await second.dispose();
      });
    }

    group('F4 Retry trigger preserved across a wake (CX1-3)', () {
      Future<ToolCallPart> seedMixedInterrupted() async {
        final cards = await rig.seedRound([
          'write_a',
          'write_b',
        ], confirm: true);
        await rig.store.resolveConfirm(
          cards[0].id,
          ConfirmStatus.allowed,
          approvalHash: callHash(callOf(cards[0])!),
        );
        await rig.store.transition(
          cards[0].id,
          from: AiMessageState.allowed,
          to: AiMessageState.running,
        );
        await rig.store.transition(
          cards[0].id,
          from: AiMessageState.running,
          to: AiMessageState.unknown,
        );
        return callOf(cards[1])!;
      }

      test('Allow during Retry after snapshot (wake on AwaitConfirms) keeps '
          'retry trigger: zero sibling runs, one model request', () async {
        rig = await Rig.create(
          permission: AiPermission.ask,
          script: [replies('recovered')],
        );
        final callB = await seedMixedInterrupted();

        final settingsEntered = Completer<void>();
        final releaseSettings = Completer<void>();
        var pausedOnce = false;
        rig.env.onSettings = () async {
          if (!pausedOnce) {
            pausedOnce = true;
            settingsEntered.complete();
            await releaseSettings.future;
          }
        };

        final retrying = await rig.driver.retry();
        await settingsEntered.future;
        // Retry owns the gate with a stale snapshot of write_b:pending;
        // allow() commits approval and records a wake on the same flight.
        expect(await rig.driver.allow(callB.id), CardAnswer.accepted);
        releaseSettings.complete();
        await (retrying as DriverStarted).done;

        expect(rig.tool('write_b').runs, isEmpty);
        final after = await rig.cards();
        expect(cardStates(after), ['write_a:unknown', 'write_b:skipped']);
        expect(confirmOf(after[1])?.reason, 'interrupted');
        expect(rig.runner.runs, 1);
        expect(rig.driver.turnState, TurnState.idle);
      });

      test('Allow during Retry before pump snapshot keeps retry trigger: zero '
          'sibling runs, one model request', () async {
        rig = await Rig.create(
          permission: AiPermission.ask,
          script: [replies('recovered')],
        );
        final callB = await seedMixedInterrupted();

        // Pause on latestTurn #1 (_healStrayStreaming) so Retry owns the
        // gate and allow() commits before _pump's first snapshot.
        final pauseStore = _PauseLatestTurnStore(rig.store, pauseOnCall: 1);
        final driver = rig.newDriver(store: pauseStore);

        final retrying = await driver.retry();
        await pauseStore.entered.future;
        expect(await driver.allow(callB.id), CardAnswer.accepted);
        pauseStore.release.complete();
        await (retrying as DriverStarted).done;

        expect(rig.tool('write_b').runs, isEmpty);
        final after = await rig.cards();
        expect(cardStates(after), ['write_a:unknown', 'write_b:skipped']);
        expect(confirmOf(after[1])?.reason, 'interrupted');
        expect(rig.runner.runs, 1);
        expect(driver.turnState, TurnState.idle);
        await driver.dispose();
      });

      test('separate Allow after Retry parks and releases gate starts with '
          'default trigger: zero sibling runs, zero model requests', () async {
        rig = await Rig.create(
          permission: AiPermission.ask,
          script: [replies('never')],
        );
        final callB = await seedMixedInterrupted();

        final retrying = await rig.driver.retry();
        await (retrying as DriverStarted).done;
        expect(rig.driver.turnState, TurnState.awaitingConfirm);
        expect(rig.runner.runs, 0);

        expect(await rig.driver.allow(callB.id), CardAnswer.accepted);
        await rig.driver.inFlight;

        expect(rig.tool('write_b').runs, isEmpty);
        final after = await rig.cards();
        expect(cardStates(after), ['write_a:unknown', 'write_b:skipped']);
        expect(confirmOf(after[1])?.reason, 'interrupted');
        expect(rig.runner.runs, 0);
        expect(rig.driver.turnState, TurnState.idle);
      });
    });

    test(
      'CX-2: timed-out write failing in grace persists batch_halted, stays a '
      'ChatToolItem, and retry skips sibling without running it',
      () async {
        final pending = Completer<ToolOutcome>();
        bool Function()? cancelled;
        final sibling = _write('write_b');
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [
            _LateErrorWriteTool(pending, onStart: (c) => cancelled = c),
            sibling,
          ],
          script: [
            replies('', calls: [toolCall('late_write'), toolCall('write_b')]),
            replies('never'),
          ],
        );
        final failStore = _FailTransitionStore(
          rig.store,
          failFrom: AiMessageState.allowed,
          failTo: AiMessageState.skipped,
        );
        await rig.driver.dispose();
        rig.driver = LoopDriver(
          conversationId: rig.conv.id,
          store: failStore,
          runner: rig.runner,
          env: rig.env,
          now: () => rig.clock(),
          toolTimeout: const Duration(milliseconds: 50),
          writeGrace: const Duration(seconds: 2),
          newBoundary: () => 'kfixedbound',
          onInternalError: (e, s) => rig.errors.add(e),
        );

        final started = await rig.driver.send([const TextPart('go')]);
        await until(() => cancelled != null && cancelled!(), what: 'timeout');
        pending.complete(const ToolOutcome.error('late boom'));
        await (started as DriverStarted).done;

        expect(failStore.thrown, 1);
        final before = await rig.cards();
        expect(cardStates(before), ['late_write:error', 'write_b:allowed']);
        expect(
          before[0].parts.whereType<ErrorPart>().single,
          const ErrorPart(code: batchHaltedCode, kind: 'halted'),
        );
        // The error row with batch_halted must remain a ChatToolItem (visible).
        final items = chatItemsOf([before[0]]);
        expect(items.single, isA<ChatToolItem>());

        final second = rig.newDriver();
        await ((await second.retry()) as DriverStarted).done;

        expect(sibling.runs, isEmpty);
        final after = await rig.cards();
        expect(cardStates(after), ['late_write:error', 'write_b:skipped']);
        expect(resultText(after[1]), writeStillRunningText);
        expect(rig.runner.runs, 1);
        expect(second.turnState, TurnState.idle);
        await second.dispose();
      },
    );

    test('Stop while read finishes and first sibling skip fails persists '
        'batch_stopped on the read so retry never runs the sibling', () async {
      final readStarted = Completer<void>();
      final readGate = Completer<void>();
      final sibling = _write('write_b');
      rig = await Rig.create(
        permission: AiPermission.auto,
        tools: [
          FakeTool(
            'read_a',
            onRun: (_, _) async {
              readStarted.complete();
              await readGate.future;
              return const ToolOutcome.ok('ok');
            },
          ),
          sibling,
        ],
        script: [
          replies('', calls: [toolCall('read_a'), toolCall('write_b')]),
          replies('never'),
        ],
      );
      final failStore = _FailTransitionStore(
        rig.store,
        failFrom: AiMessageState.allowed,
        failTo: AiMessageState.skipped,
        skipFirst: 0,
        failAll: true,
      );
      await rig.driver.dispose();
      rig.driver = LoopDriver(
        conversationId: rig.conv.id,
        store: failStore,
        runner: rig.runner,
        env: rig.env,
        now: () => rig.clock(),
        newBoundary: () => 'kfixedbound',
        onInternalError: (e, s) => rig.errors.add(e),
      );

      final started = await rig.driver.send([const TextPart('go')]);
      await readStarted.future;
      final stopping = rig.driver.stop();
      readGate.complete();
      await stopping;
      await (started as DriverStarted).done;

      final before = await rig.cards();
      expect(cardStates(before), ['read_a:done', 'write_b:allowed']);
      expect(
        before[0].parts.whereType<ErrorPart>().single,
        const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
      );

      final second = rig.newDriver();
      await ((await second.retry()) as DriverStarted).done;

      expect(sibling.runs, isEmpty);
      final after = await rig.cards();
      expect(cardStates(after), ['read_a:done', 'write_b:skipped']);
      expect(resultText(after[1]), stoppedByUserText);
      expect(rig.runner.runs, 1);
      expect(second.turnState, TurnState.idle);
      await second.dispose();
    });

    test(
      'Stop while erroring write finishes and first sibling skip fails '
      'persists batch_stopped and stays a ChatToolItem so retry skips sibling',
      () async {
        final writeStarted = Completer<void>();
        final writeGate = Completer<void>();
        final sibling = _write('write_b');
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [
            _write(
              'write_a',
              onRun: (_, _) async {
                writeStarted.complete();
                await writeGate.future;
                return const ToolOutcome.error('write failed');
              },
            ),
            sibling,
          ],
          script: [
            replies('', calls: [toolCall('write_a'), toolCall('write_b')]),
            replies('never'),
          ],
        );
        final failStore = _FailTransitionStore(
          rig.store,
          failFrom: AiMessageState.allowed,
          failTo: AiMessageState.skipped,
          skipFirst: 0,
          failAll: true,
        );
        await rig.driver.dispose();
        rig.driver = LoopDriver(
          conversationId: rig.conv.id,
          store: failStore,
          runner: rig.runner,
          env: rig.env,
          now: () => rig.clock(),
          newBoundary: () => 'kfixedbound',
          onInternalError: (e, s) => rig.errors.add(e),
        );

        final started = await rig.driver.send([const TextPart('go')]);
        await writeStarted.future;
        final stopping = rig.driver.stop();
        writeGate.complete();
        await stopping;
        await (started as DriverStarted).done;

        final before = await rig.cards();
        expect(cardStates(before), ['write_a:error', 'write_b:allowed']);
        expect(
          before[0].parts.whereType<ErrorPart>().single,
          const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
        );
        expect(chatItemsOf([before[0]]).single, isA<ChatToolItem>());

        final second = rig.newDriver();
        await ((await second.retry()) as DriverStarted).done;

        expect(sibling.runs, isEmpty);
        final after = await rig.cards();
        expect(cardStates(after), ['write_a:error', 'write_b:skipped']);
        expect(resultText(after[1]), stoppedByUserText);
        expect(rig.runner.runs, 1);
        expect(second.turnState, TurnState.idle);
        await second.dispose();
      },
    );

    test(
      'Stop while read times out (stillRunning) and first sibling skip fails '
      'persists batch_stopped on the read so retry never runs the sibling',
      () async {
        final readStarted = Completer<void>();
        final readGate = Completer<void>();
        final sibling = _write('write_b');
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [
            FakeTool(
              'read_a',
              onRun: (_, _) async {
                readStarted.complete();
                await readGate.future;
                return const ToolOutcome.ok('late');
              },
            ),
            sibling,
          ],
          script: [
            replies('', calls: [toolCall('read_a'), toolCall('write_b')]),
            replies('never'),
          ],
        );
        final failStore = _FailTransitionStore(
          rig.store,
          failFrom: AiMessageState.allowed,
          failTo: AiMessageState.skipped,
          skipFirst: 0,
          failAll: true,
        );
        await rig.driver.dispose();
        rig.driver = LoopDriver(
          conversationId: rig.conv.id,
          store: failStore,
          runner: rig.runner,
          env: rig.env,
          now: () => rig.clock(),
          toolTimeout: const Duration(milliseconds: 50),
          newBoundary: () => 'kfixedbound',
          onInternalError: (e, s) => rig.errors.add(e),
        );

        final started = await rig.driver.send([const TextPart('go')]);
        await readStarted.future;
        final stopping = rig.driver.stop();
        await stopping;
        await (started as DriverStarted).done;

        final before = await rig.cards();
        expect(cardStates(before), ['read_a:error', 'write_b:allowed']);
        expect(resultText(before[0]), toolTimedOutText);
        expect(
          before[0].parts.whereType<ErrorPart>().single,
          const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
        );
        expect(chatItemsOf([before[0]]).single, isA<ChatToolItem>());

        final second = rig.newDriver();
        await ((await second.retry()) as DriverStarted).done;

        expect(sibling.runs, isEmpty);
        final after = await rig.cards();
        expect(cardStates(after), ['read_a:error', 'write_b:skipped']);
        expect(resultText(after[1]), stoppedByUserText);
        expect(rig.runner.runs, 1);
        expect(second.turnState, TurnState.idle);
        await second.dispose();
      },
    );

    test(
      'HealRunning failure sets internalErrorView and finishes in error',
      () async {
        rig = await Rig.create(permission: AiPermission.auto);
        final cards = await rig.seedRound(['write_a', 'write_b']);
        await rig.store.transition(
          cards[0].id,
          from: AiMessageState.allowed,
          to: AiMessageState.running,
        );
        final failStore = _FailTransitionStore(
          rig.store,
          failFrom: AiMessageState.running,
          failTo: AiMessageState.unknown,
        );
        final failing = LoopDriver(
          conversationId: rig.conv.id,
          store: failStore,
          runner: rig.runner,
          env: rig.env,
          now: () => rig.clock(),
          newBoundary: () => 'kfixedbound',
          onInternalError: (e, s) => rig.errors.add(e),
        );

        await ((await failing.retry()) as DriverStarted).done;

        expect(failStore.thrown, 1);
        expect(failing.turnState, TurnState.error);
        expect(failing.lastView, internalErrorView);
        expect(rig.tool('write_b').runs, isEmpty);
        await failing.dispose();
      },
    );
  });

  group('approval scope covers only the songs shown on the card', () {
    test('ask mode queue_tracks [1,2] with only 1 shown runs only 1 even after '
        '2 becomes visible', () async {
      final remoteIds = <int>{};
      final pw = FakePlaybackWrite();
      rig = await Rig.create(
        permission: AiPermission.ask,
        tools: const [QueueTracksTool()],
        script: [
          replies(
            '',
            calls: [
              toolCall('queue_tracks', {
                'trackIds': [1, 2],
              }),
            ],
          ),
          replies('done'),
        ],
      );
      rig.env.toolEnv = fakeEnv(
        library: FakeLibrary(trackCount: 1, remoteIds: remoteIds),
        playbackWrite: pw,
      );

      await rig.send('queue both');
      expect(rig.driver.turnState, TurnState.awaitingConfirm);
      final pending = (await rig.cards()).single;

      // Preview showed only song 1; user allows with shownTrackIds: [1].
      expect(
        await rig.driver.allow(callOf(pending)!.id, shownTrackIds: const [1]),
        CardAnswer.accepted,
      );
      // Song 2 becomes visible before or as the call executes.
      remoteIds.add(2);
      await rig.driver.inFlight;

      expect(pw.queued, hasLength(1));
      expect(pw.queued.single.ids, [1]);
      final done = (await rig.cards()).single;
      expect(done.state, AiMessageState.done);
      expect(confirmOf(done)!.approvedTrackIds, [1]);
      final res = jsonDecode(resultText(done)) as Map<String, Object?>;
      expect(res['queued'], 1);
      expect(res['notApproved'], [2]);
      expect(res['notApprovedReason'], 'not on the approved card');
      expect(rig.errors, isEmpty);
    });

    test('ask mode remove_from_queue removes only entries whose track id was '
        'shown on the card', () async {
      final queueItems = <QueueEntryRef>[
        const QueueEntryRef(entryId: 101, trackId: 1),
      ];
      final pw = FakePlaybackWrite()..entries = queueItems;
      rig = await Rig.create(
        permission: AiPermission.ask,
        tools: const [RemoveFromQueueTool()],
        script: [
          replies(
            '',
            calls: [
              toolCall('remove_from_queue', {
                'entryIds': [101, 102],
              }),
            ],
          ),
          replies('done'),
        ],
      );
      rig.env.toolEnv = fakeEnv(
        playback: FakePlayback(q: QueueSnapshot(items: queueItems)),
        playbackWrite: pw,
      );

      await rig.send('remove both');
      expect(rig.driver.turnState, TurnState.awaitingConfirm);
      final pending = (await rig.cards()).single;

      // Entry 102 (track 2) appears in the queue after preview; user allowed
      // with only track 1 shown.
      queueItems.add(const QueueEntryRef(entryId: 102, trackId: 2));
      expect(
        await rig.driver.allow(callOf(pending)!.id, shownTrackIds: const [1]),
        CardAnswer.accepted,
      );
      await rig.driver.inFlight;

      expect(pw.removals, [
        [101],
      ]);
      final done = (await rig.cards()).single;
      expect(done.state, AiMessageState.done);
      final res = jsonDecode(resultText(done)) as Map<String, Object?>;
      expect(res['removed'], 1);
      expect(res['removedEntryIds'], [101]);
      expect(res['notApproved'], [102]);
      expect(res['notApprovedReason'], 'not on the approved card');
      expect(rig.errors, isEmpty);
    });

    test('old card without approvedTrackIds keeps existing behaviour', () async {
      final remoteIds = <int>{};
      final pw = FakePlaybackWrite();
      rig = await Rig.create(
        permission: AiPermission.ask,
        tools: const [QueueTracksTool()],
        script: [
          replies(
            '',
            calls: [
              toolCall('queue_tracks', {
                'trackIds': [1, 2],
              }),
            ],
          ),
          replies('done'),
        ],
      );
      rig.env.toolEnv = fakeEnv(
        library: FakeLibrary(trackCount: 1, remoteIds: remoteIds),
        playbackWrite: pw,
      );

      await rig.send('queue both');
      final pending = (await rig.cards()).single;
      // Legacy approval (or card without preview): no approvedTrackIds stored.
      await rig.store.resolveConfirm(
        pending.id,
        ConfirmStatus.allowed,
        approvalHash: callHash(callOf(pending)!),
      );
      remoteIds.add(2);

      final restarted = rig.newDriver();
      await ((await restarted.retry()) as DriverStarted).done;

      expect(pw.queued, hasLength(1));
      expect(pw.queued.single.ids, [1, 2]);
      expect(confirmOf((await rig.cards()).single)!.approvedTrackIds, isNull);
      await restarted.dispose();
    });
  });

  group('N1 skipCards lost CAS re-read', () {
    for (final kind in ['limit', 'too_large']) {
      test('Allow committing at the same moment as a $kind skip re-reads and '
          'closes without internalErrorView or tool execution', () async {
        rig = await Rig.create(
          permission: AiPermission.ask,
          script: [replies('never')],
        );
        await rig.store.append(
          NewAiMessage(
            conversationId: rig.conv.id,
            role: AiMessageRole.user,
            parts: const [TextPart('go')],
          ),
        );
        final callA = ToolCallPart.parsed(
          id: 't1-r1-0',
          name: 'write_a',
          args: const {},
        );
        final callB = ToolCallPart.parsed(
          id: 't1-r1-1',
          name: 'write_b',
          args: const {},
        );
        await rig.store.append(
          NewAiMessage(
            conversationId: rig.conv.id,
            role: AiMessageRole.assistant,
            state: kind == 'too_large'
                ? AiMessageState.error
                : AiMessageState.complete,
            parts: [
              const TextPart('x'),
              callA,
              callB,
              if (kind == 'too_large')
                const ErrorPart(code: 'too_large', kind: 'invalidResponse'),
            ],
            installId: 'plug',
            installGeneration: 1,
            pluginVersion: 3,
            model: 'm1',
          ),
        );
        if (kind == 'limit') {
          await rig.store.append(
            NewAiMessage(
              conversationId: rig.conv.id,
              role: AiMessageRole.tool,
              state: AiMessageState.error,
              parts: [
                callA,
                errorResult(callA, 'limit reached'),
                const ErrorPart(
                  code: limitReachedCode,
                  kind: 'invalidResponse',
                ),
              ],
            ),
          );
        }
        final cardB = await rig.store.append(
          NewAiMessage(
            conversationId: rig.conv.id,
            role: AiMessageRole.tool,
            state: AiMessageState.pending,
            parts: [
              callB,
              ConfirmPart(callId: callB.id, status: ConfirmStatus.pending),
            ],
          ),
        );

        late LoopDriver driver;
        final store = _RaceOnSkipStore(
          rig.store,
          targetCardId: cardB.message.id,
          // Allow commits pending -> allowed right before skipCards's
          // transition(from: pending), causing a lost CAS.
          onBeforeFirstSkip: () async {
            expect(await driver.allow(callB.id), CardAnswer.accepted);
          },
        );
        driver = rig.newDriver(store: store);

        await ((await driver.retry()) as DriverStarted).done;

        expect(rig.tool('write_a').runs, isEmpty);
        expect(rig.tool('write_b').runs, isEmpty);
        expect(rig.runner.runs, 0);
        expect(driver.turnState, TurnState.error);
        expect(
          driver.lastView,
          kind == 'limit' ? limitReachedView : tooLargeView,
        );
        final afterB = (await rig.cards()).singleWhere(
          (c) => c.id == cardB.message.id,
        );
        expect(afterB.state, AiMessageState.skipped);
        expect(
          resultText(afterB),
          kind == 'limit' ? limitSkippedText : tooLargeSkippedText,
        );
        await driver.dispose();
      });
    }

    test('concurrent close winning CAS during skipCards succeeds without '
        'internalErrorView, while a still-open row fails closed', () async {
      rig = await Rig.create(
        permission: AiPermission.ask,
        script: [replies('never')],
      );
      await rig.store.append(
        NewAiMessage(
          conversationId: rig.conv.id,
          role: AiMessageRole.user,
          parts: const [TextPart('go')],
        ),
      );
      final callA = ToolCallPart.parsed(
        id: 't1-r1-0',
        name: 'write_a',
        args: const {},
      );
      final callB = ToolCallPart.parsed(
        id: 't1-r1-1',
        name: 'write_b',
        args: const {},
      );
      await rig.store.append(
        NewAiMessage(
          conversationId: rig.conv.id,
          role: AiMessageRole.assistant,
          state: AiMessageState.complete,
          parts: [const TextPart('x'), callA, callB],
          installId: 'plug',
          installGeneration: 1,
          pluginVersion: 3,
          model: 'm1',
        ),
      );
      await rig.store.append(
        NewAiMessage(
          conversationId: rig.conv.id,
          role: AiMessageRole.tool,
          state: AiMessageState.error,
          parts: [
            callA,
            errorResult(callA, 'limit reached'),
            const ErrorPart(code: limitReachedCode, kind: 'invalidResponse'),
          ],
        ),
      );
      final cardB = await rig.store.append(
        NewAiMessage(
          conversationId: rig.conv.id,
          role: AiMessageRole.tool,
          state: AiMessageState.pending,
          parts: [
            callB,
            ConfirmPart(callId: callB.id, status: ConfirmStatus.pending),
          ],
        ),
      );

      // First: a store returning false while cardB stays open must fail
      // closed with internalErrorView.
      final stuckStore = _RaceOnSkipStore(
        rig.store,
        targetCardId: cardB.message.id,
        onBeforeFirstSkip: () async {},
        alwaysReturnFalse: true,
      );
      final stuckDriver = rig.newDriver(store: stuckStore);
      await ((await stuckDriver.retry()) as DriverStarted).done;
      expect(stuckDriver.turnState, TurnState.error);
      expect(stuckDriver.lastView, internalErrorView);
      await stuckDriver.dispose();

      // Second: concurrent deny closes cardB right before skipCards's
      // transition -> re-read sees skipped, no internalErrorView.
      late LoopDriver driver;
      final denyRaceStore = _RaceOnSkipStore(
        rig.store,
        targetCardId: cardB.message.id,
        onBeforeFirstSkip: () async {
          expect(await driver.deny(callB.id), CardAnswer.accepted);
        },
      );
      driver = rig.newDriver(store: denyRaceStore);
      await ((await driver.retry()) as DriverStarted).done;
      expect(rig.tool('write_b').runs, isEmpty);
      expect(driver.turnState, TurnState.error);
      expect(driver.lastView, limitReachedView);
      await driver.dispose();
    });

    test(
      'RC-2: send after failed running->done heals running row to unknown and '
      'tells the model the result is unknown',
      () async {
        final pw = FakePlaybackWrite();
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [FakeTool('read_a'), const QueueTracksTool()],
          script: [
            replies(
              '',
              calls: [
                toolCall('read_a'),
                toolCall('queue_tracks', {
                  'trackIds': [1],
                }),
              ],
            ),
            replies('acknowledged'),
          ],
        );
        rig.env.toolEnv = fakeEnv(playbackWrite: pw);
        final failStore = _FailTransitionStore(
          rig.store,
          failFrom: AiMessageState.running,
          failTo: AiMessageState.done,
        );
        await rig.driver.dispose();
        rig.driver = rig.newDriver(store: failStore);

        await rig.send('go');
        expect(cardStates(await rig.cards()), [
          'read_a:running',
          'queue_tracks:allowed',
        ]);

        // Healthy driver sends a new user message: closes open cards and heals
        // the running row to unknown in the same transaction.
        await rig.driver.dispose();
        rig.driver = rig.newDriver();
        await rig.send('what happened?');

        expect(pw.queued, isEmpty);
        expect(cardStates(await rig.cards()), [
          'read_a:unknown',
          'queue_tracks:skipped',
        ]);
        expect(rig.runner.runs, 2);
        expect(
          jsonEncode(rig.runner.requests.last.input),
          contains('The result is unknown'),
        );
        expect(rig.driver.turnState, TurnState.idle);
      },
    );

    test(
      '09-R03: send whose append fails leaves open cards untouched and reports '
      'DriverFailed',
      () async {
        rig = await Rig.create(
          limits: const ConversationStoreLimits(partsJsonBytes: 512),
          script: [
            replies('', calls: [toolCall('write_a'), toolCall('write_b')]),
            replies('never'),
          ],
        );
        await rig.send('go');
        expect(cardStates(await rig.cards()), [
          'write_a:pending',
          'write_b:pending',
        ]);
        final rowsBefore = (await rig.rows()).length;

        final res = await rig.driver.send([TextPart('x' * 600)]);

        expect(res, isA<DriverFailed>());
        expect((await rig.rows()).length, rowsBefore);
        expect(cardStates(await rig.cards()), [
          'write_a:pending',
          'write_b:pending',
        ]);
        expect(rig.runner.runs, 1);
      },
    );
  });
}
