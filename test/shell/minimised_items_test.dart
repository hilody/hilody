import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_messages_provider.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/shell/state/chat_place.dart';
import 'package:hilody/src/shell/state/minimised_items.dart';

import '../ai/ui/support/chat_ui_support.dart';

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
    'a chip': (
      (r) => r.container
          .read(chatAttachmentsProvider.notifier)
          .attach(const ChipPart(kind: ChipKind.song, ref: '1', label: 'x')),
      (r) => r.container.read(chatAttachmentsProvider.notifier).clearAttached(),
    ),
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

  test('both move at once: the chat is last', () async {
    final rig = _Rig();
    rig.setDraft('hello');
    rig.place.leaveBehind();
    rig.setPage(_page());
    rig.place.opened();
    rig.setPage(_page(minimised: false));
    expect(rig.kinds, [_web, _chat]);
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
