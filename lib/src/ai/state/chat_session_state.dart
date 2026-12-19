import '../domain/loop/loop_state.dart';
import '../domain/output/chat_outcome.dart';

/// What the chat screen shows of the session.
class ChatSessionState {
  const ChatSessionState({
    this.conversationId,
    this.turnState = TurnState.idle,
    this.lastView,
    this.hasStopDebt = false,
    this.recoveryPending = false,
    this.liveSaveFailed = false,
  });

  /// The open conversation; null before the first one opens.
  final int? conversationId;
  final TurnState turnState;

  /// The card the last failed round ended with (live only; after a reload
  /// the card comes from the stored error, see `cardOfStoredError`).
  final ChatOutcomeView? lastView;

  /// Whether the open conversation has an uncommitted user Stop.
  final bool hasStopDebt;

  /// Whether restart recovery for the open conversation has not yet committed.
  final bool recoveryPending;

  /// Whether the open conversation suffered a live store-write failure in this
  /// app session (distinguishes save-failure wording from crash-at-startup
  /// wording across conversation switches).
  final bool liveSaveFailed;

  ChatSessionState copyWith({
    int? conversationId,
    TurnState? turnState,
    ChatOutcomeView? lastView,
    bool? hasStopDebt,
    bool? recoveryPending,
    bool? liveSaveFailed,
  }) => ChatSessionState(
    conversationId: conversationId ?? this.conversationId,
    turnState: turnState ?? this.turnState,
    lastView: lastView ?? this.lastView,
    hasStopDebt: hasStopDebt ?? this.hasStopDebt,
    recoveryPending: recoveryPending ?? this.recoveryPending,
    liveSaveFailed: liveSaveFailed ?? this.liveSaveFailed,
  );

  @override
  bool operator ==(Object other) =>
      other is ChatSessionState &&
      other.conversationId == conversationId &&
      other.turnState == turnState &&
      identical(other.lastView, lastView) &&
      other.hasStopDebt == hasStopDebt &&
      other.recoveryPending == recoveryPending &&
      other.liveSaveFailed == liveSaveFailed;

  @override
  int get hashCode => Object.hash(
    conversationId,
    turnState,
    identityHashCode(lastView),
    hasStopDebt,
    recoveryPending,
    liveSaveFailed,
  );
}
