import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_rows.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/parts_codec.dart';
import 'package:hilody/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_driver.dart';
import 'package:hilody/src/ai/domain/loop/loop_ports.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/loop/may_execute.dart';
import 'package:hilody/src/ai/domain/output/chat_outcome.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/state/stored_error_card.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/item_caps.dart';
import 'package:hilody/src/ai/domain/tools/queue_write_tools.dart';
import 'package:hilody/src/ai/domain/tools/read_tools.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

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
  });
}
