import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/driver_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/output/chat_readiness.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart' show TrackRow;
import 'package:hilody/src/ai/state/ai_settings_providers.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_flush.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/library/domain/ask_ai_target.dart';
import 'package:hilody/src/library/state/play/play_requests.dart';
import 'package:hilody/src/plugins/data/install/remover.dart';

import '../../support/async_settle.dart';
import '../data/conversation_store_fixtures.dart';
import '../domain/tools/fake_tool_env.dart';
import 'chat_harness.dart';

class _NoTitleStore extends ConversationStore {
  _NoTitleStore(super.db);

  @override
  Future<bool> setAutoTitle(int id, String title) async =>
      throw StateError('no title');
}

class _FailingDeleteStore extends ConversationStore {
  _FailingDeleteStore(super.db);

  bool failDelete = false;
  bool failDeleteAll = false;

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
}

void main() {
  late ChatHarness t;

  Future<void> start({bool ready = true, FakeLibrary? library}) async {
    t = await ChatHarness.create(ready: ready, library: library);
  }

  tearDown(() async => t.dispose());

  int openId() => t.session.state.conversationId!;
  Future<List<AiMessage>> transcript() async => [
    for (final m in await t.store.messages(openId(), limit: 100)) m.message,
  ];
  bool debt(int id) => t.container.read(aiStopDebtProvider).hasDebt(id);

  /// A turn that goes on until the test ends.
  void keepRunning() => t.standIn.onSend = (driver) {
    driver.emit(TurnState.streaming);
    return Completer<void>().future;
  };

  /// A Stop that the store does not take: it stays owed.
  void failStop() => t.standIn.onStop = (driver) async {
    driver.env.stopDebt.mark(driver.conversationId);
    driver.emit(TurnState.error, view: internalErrorView);
  };

  /// The row of a finished call that replaced the queue [tracks], in a new
  /// turn of the open chat. Returns the row's id.
  Future<int> swappedQueue({
    List<int> tracks = const [1, 2, 3],
    int playing = 1,
  }) async {
    final chat = await t.session.newConversation();
    await addUser(t.store, chat, 'swap');
    final card = (await toolRound(
      t.store,
      chat,
      callId: 'c1',
      install: t.installId,
    )).card;
    await t.store.transition(
      card,
      from: AiMessageState.allowed,
      to: AiMessageState.running,
    );
    await t.store.transition(
      card,
      from: AiMessageState.running,
      to: AiMessageState.done,
      parts: [
        call('c1'),
        ToolResultPart(
          id: 'c1',
          name: 'search_library',
          content: const [TextPart('ok')],
        ),
        DonePart(
          callId: 'c1',
          replacedQueue: ReplacedQueueSnapshot(
            tracks: tracks,
            userOrder: tracks,
            shuffled: false,
            previousIndex: playing,
          ),
        ),
      ],
    );
    return card;
  }

  test('send with missing data returns missingData and keeps chips', () async {
    await start();
    const chip = ChipPart(kind: ChipKind.playlist, ref: 'gone', label: 'Old');
    t.container.read(chatAttachmentsProvider.notifier).attach(chip);
    const refusal = SendMissingData([ChipUnavailable(chip, 'gone')]);
    t.standIn.failure = refusal;

    final result = await t.session.send('what is in it?');

    expect(result, same(refusal));
    expect(t.standIn.requests.single.chips, [chip]);
    expect(t.standIn.log, isNot(contains('send ${openId()}')));
    expect(t.container.read(chatAttachmentsProvider).attached, [chip]);
    expect(await t.store.latestSeq(openId()), 0);
    expect(
      t.standIn.requests.single.maxPartsBytes,
      t.store.limits.partsJsonBytes,
    );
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

  group('a send of named chips', () {
    const divide = ChipPart(kind: ChipKind.album, ref: 'd', label: 'Divide');
    const playing = ChipPart(kind: ChipKind.nowPlaying, label: 'Shape of You');
    const text = 'So sánh @Divide với @nowplaying';
    const mentions = {'@Divide': divide, '@nowplaying': playing};

    ChatAttachments attachments() => t.container.read(chatAttachmentsProvider);

    Future<SendSent> sendNamed(String text, Map<String, ChipPart> named) async {
      final sent = await t.session.send(text, mentions: named) as SendSent;
      await sent.done;
      return sent;
    }

    test('stores each chip and its data where the text names it', () async {
      await start();

      final sent = await sendNamed(text, mentions);

      expect(sent.userMessageId, isNotNull);
      expect(t.standIn.requests.single.text, 'So sánh {{@1}} với {{@2}}');
      expect(t.standIn.requests.single.chips, [divide, playing]);
      final parts = (await transcript()).first.parts;
      expect(parts, const [
        TextPart('So sánh '),
        divide,
        DataPart(
          source: DataSource.album,
          text: 'data of Divide',
          display: '@Divide',
        ),
        TextPart(' với '),
        playing,
        DataPart(
          source: DataSource.nowPlaying,
          text: 'data of Shape of You',
          display: '@nowplaying',
        ),
      ]);
      for (final p in parts.whereType<TextPart>()) {
        expect(p.text, isNot(contains('Divide')));
      }
    });

    test('keeps the names it sent, for an undo or a paste', () async {
      await start();
      t.container.read(chatAttachmentsProvider.notifier).attach(divide);

      final sent = await sendNamed('see @Divide', const {'@Divide': divide});

      expect(sent.userMessageId, isNotNull);
      expect(attachments().named, {'@Divide': divide});
    });

    test('takes only the chips it was given and keeps the others', () async {
      await start();
      t.container.read(chatAttachmentsProvider.notifier).attach(divide);

      await sendNamed('hello', const {});

      expect(t.standIn.requests.single.chips, isEmpty);
      expect((await transcript()).first.parts, const [TextPart('hello')]);
      expect(attachments().attached, [divide]);
    });

    test('that came back without a chip\'s data stores nothing', () async {
      await start();
      t.standIn.dropChipData = true;

      final result = await t.session.send(text, mentions: mentions);

      expect(result, isA<SendFailed>());
      expect(t.standIn.log, isNot(contains('send ${openId()}')));
      expect(await t.store.latestSeq(openId()), 0);
    });

    test('that the engine refuses sends nothing and keeps the names', () async {
      await start();
      t.container.read(chatAttachmentsProvider.notifier).attach(divide);
      const refusal = SendMissingData([ChipUnavailable(divide, 'kept out')]);
      t.standIn.failure = refusal;

      final result = await t.session.send(
        '@Divide',
        mentions: const {'@Divide': divide},
      );

      expect(result, same(refusal));
      expect(t.standIn.log, isNot(contains('send ${openId()}')));
      expect(attachments().named, {'@Divide': divide});
    });

    test('titles the chat with the names', () async {
      await start();

      await sendNamed(text, mentions);

      expect((await t.store.conversation(openId()))!.title, text);
    });
  });

  test('send is blocked while the plugin has no key', () async {
    await start(ready: false);
    final result = await t.session.send('hi');
    expect(result, isA<SendBlocked>());
    expect((result as SendBlocked).readiness, isA<ChatNeedsKey>());
    expect(t.engine.streamRequests, isEmpty);
    expect(t.standIn.requests, isEmpty);
  });

  test('opening another conversation stops the turn', () async {
    await start();
    keepRunning();
    await t.session.send('go');
    final first = openId();
    final other = await t.store.create(
      title: 'o',
      permission: AiPermission.ask,
    );

    expect(await t.session.open(other.id), isTrue);

    expect(openId(), other.id);
    expect(
      t.standIn.log,
      containsAllInOrder(['disposed $first', 'recover ${other.id}']),
    );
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

  test('delete during a running tool waits, then deletes', () async {
    await start();
    keepRunning();
    await t.session.send('go');
    final id = openId();
    final gate = t.standIn.holdDispose = Completer<void>();

    var deleted = false;
    final deleting = t.session.delete(id).then((_) => deleted = true);
    await pumpEventQueue();
    // reuse-ok: test-real-sleep: negative-wait: the delete must stay pending while the turn ends; a wrong early delete needs time to land
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(deleted, isFalse, reason: 'the turn has not ended');
    expect(await t.store.conversation(id), isNotNull);

    gate.complete();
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
    keepRunning();
    await t.session.send('go');
    final first = openId();

    await t.session.deleteAll();

    expect(t.standIn.log, contains('disposed $first'));
    expect(t.logs.cleared, [t.installId]);
    expect(await t.store.list(), isEmpty, reason: 'no history is left');
    final all = await t.h.db.select(t.h.db.aiConversations).get();
    expect(all, hasLength(1), reason: 'only the new empty chat is left');
    expect(await t.store.latestSeq(all.single.id), 0);
  });

  test('flushChat writes the live text', () async {
    await start();
    keepRunning();
    await t.session.send('go');

    await flushChat(t.container);

    expect(t.standIn.log, contains('flushLive ${openId()}'));
  });

  test('disposing the container mid-run cancels the runner', () async {
    await start();
    keepRunning();
    await t.session.send('go');
    final id = openId();

    t.disposeContainer();

    await until(() => t.standIn.log.contains('disposed $id'));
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
    'replayQueue plays the replaced queue; older turns are refused',
    () async {
      await start();
      final tool = await swappedQueue();

      expect(await t.session.replayQueue(tool), ReplayResult.played);
      expect(t.playbackWrite.plays.single.ids, [1, 2, 3]);
      expect(t.playbackWrite.plays.single.startIndex, 1);

      await addUser(t.store, openId(), 'another');
      expect(await t.session.replayQueue(tool), ReplayResult.notLatestTurn);
      expect(t.playbackWrite.plays, hasLength(1));
    },
  );

  test('replayQueue starts at the second copy of a repeated song', () async {
    await start();
    final tool = await swappedQueue(tracks: const [1, 2, 1], playing: 2);
    expect(await t.session.replayQueue(tool), ReplayResult.played);
    expect(t.playbackWrite.plays.single.startIndex, 2);
  });

  test('replayQueue plays online songs of the replaced queue', () async {
    await start(library: FakeLibrary(trackCount: 2, remoteIds: {3}));
    final tool = await swappedQueue();
    expect(await t.session.replayQueue(tool), ReplayResult.played);
    expect(t.playbackWrite.plays.single.ids, [1, 2, 3]);
  });

  test('replayQueue dropped by a play started during its reads', () async {
    final library = _HeldLibrary();
    await start(library: library);
    final tool = await swappedQueue();

    library.hold = true;
    final replay = t.session.replayQueue(tool);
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
    const states = [
      TurnState.streaming,
      TurnState.awaitingConfirm,
      TurnState.runningTools,
      TurnState.streaming,
      TurnState.idle,
    ];

    for (final state in states) {
      t.standIn.driverNow.emit(state);
      await pumpEventQueue();
    }

    expect(seen, states);
  });

  test('the answers to a card reach the engine and come back', () async {
    await start();
    await t.session.newConversation();
    t.standIn.answer = CardAnswer.accepted;

    expect(
      await t.session.allow('c1', shownTrackIds: [1, 2]),
      CardAnswer.accepted,
    );
    expect(await t.session.deny('c2'), CardAnswer.accepted);

    expect(
      [for (final a in t.standIn.answers) (a.command, a.callId)],
      [('allow', 'c1'), ('deny', 'c2')],
    );
    expect(t.standIn.answers.first.shownTrackIds, [1, 2]);
  });

  test('a reopened chat shows what the engine finds in it', () async {
    await start();
    t.standIn.onInspect = (driver) async =>
        driver.emit(TurnState.awaitingConfirm);

    await t.session.newConversation();
    await pumpEventQueue();

    expect(t.session.state.turnState, TurnState.awaitingConfirm);
  });

  test('opening a chat closes what a crash left streaming', () async {
    await start();
    final chat = (await t.store.create(
      title: 'c',
      permission: AiPermission.ask,
    )).id;
    await addUser(t.store, chat);
    final reply = await addStreaming(t.store, chat, install: t.installId);

    expect(await t.session.open(chat), isTrue);

    final row = (await transcript()).singleWhere((m) => m.id == reply);
    expect(row.state, isNot(AiMessageState.streaming));
  });

  test('a failed recovery stays pending until a reopening writes it', () async {
    await start();
    t.standIn.onRecover = (driver) async {
      driver.turnState = TurnState.error;
      driver.lastView = internalErrorView;
    };
    final a = await t.session.newConversation();
    final b = (await t.store.create(
      title: 'b',
      permission: AiPermission.ask,
    )).id;
    Future<void> reopen() async {
      expect(await t.session.open(b), isTrue);
      expect(await t.session.open(a), isTrue);
    }

    expect(t.session.state.recoveryPending, isTrue);
    expect(t.session.state.liveSaveFailed, isTrue);
    // Recovery reports nothing on the streams: read from the driver.
    expect(t.session.state.turnState, TurnState.error);
    expect(t.session.state.lastView, same(internalErrorView));
    await reopen();
    expect(t.session.state.recoveryPending, isTrue);

    t.standIn.onRecover = null;
    await reopen();
    expect(t.session.state.recoveryPending, isFalse);

    // Written once: a later driver is not told to recover again.
    t.standIn.onRecover = (_) async {};
    await reopen();
    expect(t.session.state.recoveryPending, isFalse);
  });

  test(
    'every driver of the session shares the write and Stop trackers',
    () async {
      await start();
      final a = await t.session.newConversation();
      final b = (await t.store.create(
        title: 'b',
        permission: AiPermission.ask,
      )).id;

      expect(await t.session.open(b), isTrue);
      expect(await t.session.open(a), isTrue);

      expect([for (final d in t.standIn.drivers) d.conversationId], [a, b, a]);
      for (final driver in t.standIn.drivers) {
        expect(
          driver.env.detachedWrites,
          same(t.container.read(aiDetachedWritesProvider)),
        );
        expect(driver.env.stopDebt, same(t.container.read(aiStopDebtProvider)));
      }
    },
  );

  test(
    'Stop debt stays across a switch and shows on the reopened chat',
    () async {
      await start();
      failStop();
      await t.sendAndWait('go');
      final a = openId();
      await t.session.stop();
      expect(t.session.state.hasStopDebt, isTrue);

      expect(await t.session.newConversation(), isNot(a));
      expect(t.session.state.hasStopDebt, isFalse);
      expect(await t.session.open(a), isTrue);
      expect(t.session.state.hasStopDebt, isTrue);

      t.container.read(aiStopDebtProvider).clear(a);
      expect(t.session.state.hasStopDebt, isFalse);
    },
  );

  test('K3: failed delete and deleteAll keep Stop debt; successful single '
      'delete keeps other conversations debt', () async {
    late _FailingDeleteStore store;
    t = await ChatHarness.create(
      makeStore: (db) => store = _FailingDeleteStore(db),
    );
    failStop();
    await t.sendAndWait('write A');
    final a = openId();
    await t.session.stop();

    store.failDelete = true;
    await expectLater(t.session.delete(a), throwsStateError);
    store.failDelete = false;
    expect(debt(a), isTrue);
    store.failDeleteAll = true;
    await expectLater(t.session.deleteAll(), throwsStateError);
    store.failDeleteAll = false;
    expect(debt(a), isTrue);

    final b = await t.session.newConversation();
    await t.sendAndWait('hello B');
    await t.session.delete(b);
    expect(debt(a), isTrue);
    await t.session.delete(a);
    expect(debt(a), isFalse);
  });

  test(
    'invalidating chatSessionProvider during a held Stop keeps the debt',
    () async {
      await start();
      final release = Completer<void>();
      t.standIn.onStop = (driver) async {
        driver.env.stopDebt.mark(driver.conversationId);
        await release.future;
      };
      await t.sendAndWait('go');
      final a = openId();
      final stopping = t.session.stop();
      await until(() => debt(a));

      t.container.invalidate(chatSessionProvider);
      expect(await t.session.open(a), isTrue);
      expect(t.session.state.hasStopDebt, isTrue);

      release.complete();
      await stopping;
      expect(t.session.state.hasStopDebt, isTrue);
      expect(debt(a), isTrue);
    },
  );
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
