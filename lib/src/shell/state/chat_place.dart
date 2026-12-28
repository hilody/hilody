import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/domain/loop/loop_state.dart';
import '../../ai/domain/output/chat_outcome.dart';
import '../../ai/state/chat_attachments.dart';
import '../../ai/state/chat_messages_provider.dart';
import '../../ai/state/chat_session.dart';
import '../../ai/state/chat_view/composer_draft.dart';
import 'minimised_items.dart';

/// Where the phone's chat is: never opened or put away, on screen, on its way
/// out, or waiting in the round button.
enum ChatPlace { away, open, leaving, minimised }

class ChatPlaceNotifier extends Notifier<ChatPlace> {
  @override
  ChatPlace build() => ChatPlace.away;

  void opened() => state = ChatPlace.open;

  /// The chat page starts to leave.
  void left() {
    if (state == ChatPlace.open) state = ChatPlace.leaving;
  }

  /// The chat page is gone.
  void landed() {
    if (state == ChatPlace.leaving) state = ChatPlace.minimised;
  }

  /// Minimised without a page leaving: it left earlier.
  void leaveBehind() => state = ChatPlace.minimised;

  void putAway() => state = ChatPlace.away;
}

final chatPlaceProvider = NotifierProvider<ChatPlaceNotifier, ChatPlace>(
  ChatPlaceNotifier.new,
);

/// The chat's entry among the minimised things; null while there is nothing to
/// come back to. It is there from the first message on, not minimised yet, so
/// the dock has the button's room before the page leaves.
class MinimisedChat extends Notifier<MinimisedItem?> {
  /// The last known answer: it counts while the conversation or its messages
  /// load.
  var _hasMessages = false;

  /// The conversation [_unseen] and [_stopped] are about.
  int? _conversation;

  /// A turn ran while the page was leaving or gone: how it ended is news
  /// until the chat is opened.
  var _unseen = false;

  /// The user stopped the last turn: its end is no news.
  var _stopped = false;

  /// Feeds [_stopped]. Not a `ref.listen`: Riverpod pauses that one from a
  /// watched change to the rebuild, and a Stop shows only for a moment.
  ProviderSubscription<ChatSessionState>? _session;

  void _noteStop(ChatSessionState? before, ChatSessionState now) {
    if (now.turnState.isRunning && !(before?.turnState.isRunning ?? false)) {
      _stopped = false;
    }
    if (now.hasStopDebt) {
      _stopped = true;
    }
  }

  @override
  MinimisedItem? build() {
    final place = ref.watch(chatPlaceProvider);
    // Before any chat provider: watching one starts the chat engine.
    if (place == ChatPlace.away) {
      _session?.close();
      _session = null;
      _hasMessages = false;
      _unseen = _stopped = false;
      return null;
    }
    // The debt is here only to rebuild when it alone sets [_stopped].
    final (id, turn, _, card) = ref.watch(
      chatSessionProvider.select(
        (s) => (s.conversationId, s.turnState, s.hasStopDebt, s.lastView?.card),
      ),
    );
    _session = ref.listen(
      chatSessionProvider,
      _noteStop,
      fireImmediately: true,
    );
    final running = turn.isRunning;
    if (id != null && id != _conversation) {
      _conversation = id;
      _unseen = false;
    }
    if (place == ChatPlace.open) {
      _unseen = false;
    } else if (running) {
      _unseen = true;
    }
    final loaded = id == null
        ? null
        : ref.watch(
            chatMessagesProvider(id)
                .select((read) => read.value?.messages.isNotEmpty),
          );
    _hasMessages = loaded ?? _hasMessages;
    final draft = ref.watch(
      composerDraftProvider.select((v) => v.text.trim().isNotEmpty),
    );
    final chips = ref.watch(
      chatAttachmentsProvider.select((a) => a.attached.isNotEmpty),
    );
    if (!(_hasMessages || draft || chips || running)) return null;
    return (
      kind: MinimisedKind.chat,
      id: 'chat',
      name: null,
      detail: null,
      status: switch (turn) {
        TurnState.awaitingConfirm => MinimisedStatus.needsUser,
        TurnState.streaming ||
        TurnState.runningTools => MinimisedStatus.answering,
        // Idle is also how a timed out or cut off turn ends: its card says.
        TurnState.idle when _unseen && !_stopped =>
          card == null || card == ChatCardKind.timeout
              ? MinimisedStatus.answered
              : MinimisedStatus.failed,
        TurnState.idle => MinimisedStatus.idle,
        TurnState.error =>
          _unseen ? MinimisedStatus.failed : MinimisedStatus.idle,
      },
      minimised: place == ChatPlace.minimised,
    );
  }
}

final minimisedChatProvider = NotifierProvider<MinimisedChat, MinimisedItem?>(
  MinimisedChat.new,
);
