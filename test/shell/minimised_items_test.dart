import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/output/chat_outcome.dart';
import 'package:hilody/src/ai/state/chat_messages_provider.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/shell/state/chat_place.dart';
import 'package:hilody/src/shell/state/minimised_items.dart';

import '../ai/state/chat_harness.dart';
import '../ai/ui/support/chat_ui_support.dart';
import '../support/async_settle.dart';

const _web = MinimisedKind.web;
const _chat = MinimisedKind.chat;

MinimisedItem _page({
  String id = 'plugin',
  String name = 'Top songs',
  bool minimised = true,
}) => (
  kind: _web,
  id: id,
  name: name,
  detail: null,
  status: MinimisedStatus.idle,
  minimised: minimised,
);

/// The fake session, which can also lose its conversation for a moment.
class _Session extends FakeChatSession {
  _Session({super.open});

  void closeConversation() => state = const ChatSessionState();
}

/// A container with a fake chat session and the list kept computed.
class _Rig {
  _Rig({int? open = 1}) : session = _Session(open: open) {
    container = ProviderContainer(overrides: chatUiOverrides(session: session));
    addTearDown(container.dispose);
    container.listen(minimisedItemsProvider, (_, _) {});
  }

  final _Session session;
  late final ProviderContainer container;

  ChatPlaceNotifier get place => container.read(chatPlaceProvider.notifier);

  List<MinimisedItem> get items => container.read(minimisedItemsProvider);

  List<MinimisedKind> get kinds => [for (final i in items) i.kind];

  void setPage(MinimisedItem? page) =>
      container.read(minimisedItemsProvider.notifier).setWebPage(page);

  void setDraft(String text) => container
      .read(composerDraftProvider.notifier)
      .set(TextEditingValue(text: text));

  void setMessages(int count) => container
      .read(fakeChatMessagesProvider.notifier)
      .set([for (var i = 1; i <= count; i++) chatMessage(i)]);

  /// Lets the loads and the rebuilds run.
  Future<void> settle() async {
    await Future<void>.delayed(Duration.zero);
    // A rebuild may only now start a load.
    container.read(minimisedItemsProvider);
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('place away: no entry, and the chat engine is not started', () async {
    final rig = _Rig();
    rig.setDraft('hello');
    rig.setPage(_page());
    await rig.settle();
    expect(rig.kinds, [_web]);
    // ignore: deprecated_member_use -- riverpod 3.5 has no `.exist` yet
    expect(rig.container.exists(chatSessionProvider), isFalse);
    // ignore: deprecated_member_use -- riverpod 3.5 has no `.exist` yet
    expect(rig.container.exists(chatMessagesProvider(1)), isFalse);
  });

  test('nothing to come back to: no entry; a blank draft is nothing', () async {
    final rig = _Rig();
    rig.place.leaveBehind();
    rig.setDraft('  \n ');
    await rig.settle();
    expect(rig.items, isEmpty);
  });

  final sources = <String, (void Function(_Rig), void Function(_Rig))>{
    'a message': ((r) => r.setMessages(1), (r) => r.setMessages(0)),
    'a draft': ((r) => r.setDraft('hello'), (r) => r.setDraft('')),
    'a mention': ((r) => r.setDraft('@nowplaying'), (r) => r.setDraft('')),
    for (final turn in [
      TurnState.streaming,
      TurnState.runningTools,
      TurnState.awaitingConfirm,
    ])
      'a turn ${turn.name}': (
        (r) => r.session.setTurn(turn),
        (r) => r.session.setTurn(TurnState.idle),
      ),
  };
  for (final MapEntry(:key, value: (add, take)) in sources.entries) {
    test('$key alone makes the entry, and its end takes it', () async {
      final rig = _Rig();
      rig.place.opened();
      await rig.settle();
      expect(rig.items, isEmpty);
      add(rig);
      await rig.settle();
      expect(rig.kinds, [_chat]);
      expect(rig.items.single.name, isNull);
      expect(rig.items.single.minimised, isFalse);
      take(rig);
      await rig.settle();
      expect(rig.items, isEmpty);
    });
  }

  test('the skill alone is a blank draft', () async {
    final rig = _Rig();
    rig.place.opened();
    rig.container.read(composerDraftProvider.notifier).seatSkill('/DJ');
    await rig.settle();
    expect(rig.items, isEmpty);
    rig.setDraft('/DJ hỏi');
    await rig.settle();
    expect(rig.kinds, [_chat]);
  });

  test('minimised only once the page has landed or was left behind', () async {
    final rig = _Rig();
    rig.setDraft('hello');
    rig.place.opened();
    rig.place.landed();
    expect(rig.items.single.minimised, isFalse);
    rig.place.left();
    expect(rig.items.single.minimised, isFalse);
    rig.place.landed();
    expect(rig.items.single.minimised, isTrue);
    rig.place.left();
    expect(rig.items.single.minimised, isTrue);
    rig.place.putAway();
    expect(rig.items, isEmpty);
    rig.place.leaveBehind();
    expect(rig.items.single.minimised, isTrue);
  });

  test('the order: new, minimised or brought back goes last; a title does '
      'not', () async {
    final rig = _Rig();
    rig.setDraft('hello');
    rig.place.leaveBehind();
    expect(rig.kinds, [_chat]);
    rig.setPage(_page());
    expect(rig.kinds, [_chat, _web]);

    rig.place.opened();
    expect(rig.kinds, [_web, _chat]);
    rig.setPage(_page(name: 'New title'));
    expect(rig.kinds, [_web, _chat]);
    expect(rig.items.first.name, 'New title');

    rig.setPage(_page(minimised: false));
    expect(rig.kinds, [_chat, _web]);
    rig.setPage(_page(id: 'other', minimised: false));
    expect(rig.kinds, [_chat, _web]);
    rig.place.leaveBehind();
    expect(rig.kinds, [_web, _chat]);
    rig.setPage(_page(id: 'third', minimised: false));
    expect(rig.kinds, [_chat, _web]);
  });

  test('the web page goes and the chat stays, and the other way round', () {
    final rig = _Rig();
    rig.setDraft('hello');
    rig.place.leaveBehind();
    rig.setPage(_page());
    rig.setPage(null);
    expect(rig.kinds, [_chat]);
    rig.setPage(_page());
    rig.place.putAway();
    expect(rig.kinds, [_web]);
  });

  test('no conversation for a moment keeps the same entry', () async {
    final rig = _Rig(open: null);
    rig.setMessages(1);
    rig.place.leaveBehind();
    await rig.settle();
    expect(rig.items, isEmpty);
    await rig.session.open(1);
    await rig.settle();
    final before = rig.items.single;
    var changes = 0;
    rig.container.listen(minimisedChatProvider, (_, _) => changes++);
    rig.session.closeConversation();
    expect(rig.items.single, before);
    // Another conversation: its messages are not loaded yet.
    await rig.session.open(2);
    expect(rig.items.single, before);
    await rig.settle();
    expect(rig.items.single, before);
    expect(changes, 0);
  });

  MinimisedStatus status(_Rig rig) =>
      rig.items.singleWhere((i) => i.kind == _chat).status;

  Future<void> turn(_Rig rig, TurnState to) async {
    // The session exists only once the list has looked at the chat.
    await rig.settle();
    rig.session.setTurn(to);
    await rig.settle();
  }

  /// A chat waiting in the button, with a draft to come back to.
  Future<_Rig> waiting() async {
    final rig = _Rig();
    rig.setDraft('hello');
    rig.place.leaveBehind();
    await rig.settle();
    return rig;
  }

  /// A chat whose page leaves with a turn running.
  Future<_Rig> leaving() async {
    final rig = _Rig();
    rig.setDraft('hello');
    rig.place.opened();
    await turn(rig, TurnState.streaming);
    rig.place.left();
    await rig.settle();
    return rig;
  }

  for (final (running, said) in [
    (TurnState.streaming, MinimisedStatus.answering),
    (TurnState.runningTools, MinimisedStatus.answering),
    (TurnState.awaitingConfirm, MinimisedStatus.needsUser),
  ]) {
    test('a turn ${running.name} says ${said.name}', () async {
      final rig = await waiting();
      await turn(rig, running);
      expect(status(rig), said);
    });
  }

  for (final (end, said) in [
    (TurnState.idle, MinimisedStatus.answered),
    (TurnState.error, MinimisedStatus.failed),
  ]) {
    test('a turn that ran unseen ends as ${said.name}, until the chat is '
        'opened', () async {
      final rig = await waiting();
      await turn(rig, TurnState.streaming);
      await turn(rig, end);
      expect(status(rig), said);
      rig.place.opened();
      expect(status(rig), MinimisedStatus.idle);
      rig.place.leaveBehind();
      expect(status(rig), MinimisedStatus.idle);
    });

    test('a turn the user saw end as ${end.name} says nothing', () async {
      final rig = _Rig();
      rig.setDraft('hello');
      rig.place.opened();
      await turn(rig, TurnState.streaming);
      await turn(rig, end);
      rig.place.left();
      rig.place.landed();
      await rig.settle();
      expect(status(rig), MinimisedStatus.idle);
    });
  }

  test('an answer that ends while the page leaves is news', () async {
    final rig = await leaving();
    await turn(rig, TurnState.idle);
    rig.place.landed();
    expect(status(rig), MinimisedStatus.answered);
  });

  for (final (card, said) in [
    (ChatCardKind.timeout, MinimisedStatus.failed),
    (ChatCardKind.stopped, MinimisedStatus.idle),
  ]) {
    test('an unseen turn idle with a ${card.name} card says '
        '${said.name}', () async {
      final rig = await waiting();
      await turn(rig, TurnState.streaming);
      rig.session.setView(
        ChatOutcomeView(end: ChatMessageEnd.stopped, card: card),
      );
      await turn(rig, TurnState.idle);
      expect(status(rig), said);
    });
  }

  test('a Stop while the text streams, then leaving at once, leaves nothing '
      'to report', () async {
    final t = await ChatHarness.create();
    addTearDown(t.dispose);
    final turn = Completer<void>();
    t.standIn
      ..onSend = (driver) {
        driver.emit(TurnState.streaming);
        return turn.future;
      }
      ..onStop = (driver) async {
        // Owed while it is being saved, like every Stop.
        final debt = driver.env.stopDebt;
        final token = debt.mark(driver.conversationId);
        debt.clear(driver.conversationId, token: token);
        driver.emit(TurnState.idle);
        turn.complete();
      };
    final c = t.container;
    c.listen(minimisedItemsProvider, (_, _) {});
    final place = c.read(chatPlaceProvider.notifier)..opened();
    final sent = await t.session.send('go') as SendSent;
    await pumpEventQueue();

    final stopped = t.session.stop();
    place.left();
    expect(
      c.read(minimisedItemsProvider).single.status,
      MinimisedStatus.answering,
    );
    place.landed();
    await stopped;
    await sent.done;
    await pumpEventQueue();
    await until(() => c.read(minimisedItemsProvider).isNotEmpty);

    expect(t.session.state.turnState, TurnState.idle);
    expect(c.read(minimisedItemsProvider).single.status, MinimisedStatus.idle);
  });

  test('a stopped turn leaves nothing to report', () async {
    final rig = await leaving();
    rig.session.setStopDebt(true);
    await rig.settle();
    // The debt is settled before the turn has ended.
    rig.session.setStopDebt(false);
    await rig.settle();
    await turn(rig, TurnState.idle);
    rig.place.landed();
    expect(status(rig), MinimisedStatus.idle);
    // The next answer is news again.
    await turn(rig, TurnState.streaming);
    await turn(rig, TurnState.idle);
    expect(status(rig), MinimisedStatus.answered);
  });

  test('a turn that needs the user moves the chat in front of the web '
      'page', () async {
    final rig = await waiting();
    rig.setPage(_page());
    await turn(rig, TurnState.streaming);
    expect(rig.kinds, [_chat, _web]);
    await turn(rig, TurnState.awaitingConfirm);
    expect(rig.kinds, [_web, _chat]);
  });

  test('a chat that waits stays in front of a page minimised after it, until '
      'it is answered', () async {
    final rig = await waiting();
    await turn(rig, TurnState.awaitingConfirm);
    rig.setPage(_page(minimised: false));
    rig.setPage(_page());
    expect(rig.kinds, [_web, _chat]);

    await turn(rig, TurnState.streaming);
    rig.setPage(_page(minimised: false));
    rig.setPage(_page());
    expect(rig.kinds, [_chat, _web]);
  });

  test('everything deleted: the entry goes', () async {
    final rig = _Rig();
    rig.setMessages(2);
    rig.place.leaveBehind();
    await rig.settle();
    expect(rig.kinds, [_chat]);
    rig.setMessages(0);
    await rig.session.delete(1);
    await rig.settle();
    expect(rig.items, isEmpty);
  });
}
