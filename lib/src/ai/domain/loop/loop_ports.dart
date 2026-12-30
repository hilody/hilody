import '../../../plugins/domain/package/chat_spec.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import '../conversation/ai_conversation.dart';
import '../conversation/ai_message.dart';
import '../conversation/parts.dart';
import '../settings/tool_groups.dart';
import '../tools/ai_tool_registry.dart';
import '../tools/tool_env.dart';
import 'detached_writes.dart';
import 'stop_debt.dart';

export 'detached_writes.dart';
export 'stop_debt.dart';

bool _allGroupsOn(AiToolGroup group) => true;

/// The user's settings a round or a tool run reads. Read fresh before every
/// round and every call.
class LoopSettings {
  const LoopSettings({
    this.groupEnabled = _allGroupsOn,
    this.instructions = '',
    this.maxRounds = 6,
  });

  final bool Function(AiToolGroup group) groupEnabled;

  /// The user's general instructions (`ai.instructions`).
  final String instructions;

  /// Rounds that offer tools before the final round.
  final int maxRounds;
}

/// A stored message as the input builder reads it: the message and its
/// provider blob text (kept out of [AiMessage] because the UI never needs it).
class HistoryRow {
  const HistoryRow(this.message, {this.providerJson});

  final AiMessage message;

  /// The blob of an assistant message, or the store's too-large marker.
  final String? providerJson;
}

/// The plugin install, version and model a blob is bound to.
class ChatBinding {
  const ChatBinding({
    required this.installId,
    required this.installGeneration,
    required this.pluginVersion,
    required this.model,
  });

  final String installId;
  final int installGeneration;
  final int pluginVersion;
  final String model;

  bool matches(AiMessage m) =>
      m.installId == installId &&
      m.installGeneration == installGeneration &&
      m.pluginVersion == pluginVersion &&
      m.model == model;
}

/// The installed chat plugin a conversation is bound to, as of now.
class LoopPlugin {
  const LoopPlugin({
    required this.installId,
    required this.installGeneration,
    required this.version,
    required this.model,
    required this.capabilities,
    this.maxOutputTokens,
    this.host,
    this.pausedUntil,
  });

  final String installId;
  final int installGeneration;
  final int version;

  /// The model a request uses: the conversation's, else the plugin's own.
  final String model;
  final ChatCapabilities capabilities;
  final int? maxOutputTokens;

  /// The host a network card names.
  final String? host;

  /// End of the plugin's pause, if it is paused.
  final DateTime? pausedUntil;
}

/// What the loop needs from the app besides the store and the runner.
abstract interface class LoopEnvironment {
  AiToolRegistry get registry;

  /// The ports tools use (the driver adds the turn's item usage).
  ToolEnv get toolEnv;

  /// App-scoped tracker of timed-out write futures still pending past grace.
  DetachedWriteTracker get detachedWrites;

  /// Session-scoped tracker of uncommitted user Stops (survives driver
  /// replacement).
  StopDebtTracker get stopDebt;

  Future<LoopSettings> settings();

  /// The plugin [conversation] is bound to now; null when it is not
  /// installed (any more).
  Future<LoopPlugin?> plugin(AiConversation conversation);
}

/// One model round.
class ModelRoundRequest {
  const ModelRoundRequest({required this.conversation, required this.input});

  final AiConversation conversation;

  /// The plugin's `input` object (chat contract).
  final Map<String, Object?> input;
}

/// Runs one model round on the plugin.
abstract interface class ModelRoundRunner {
  /// Runs the round; [onDelta] gets each piece of streamed text. Never
  /// throws for a failed run: that is a [RunOutcome].
  Future<RunOutcome> run(
    ModelRoundRequest request, {
    required void Function(String delta) onDelta,
  });

  /// Cancels the run in flight (the user stopped); a no-op when none runs.
  void cancel();

  /// Records that the parser refused the output of the round [request] ran
  /// ([reason] is a fixed developer string, never plugin text).
  void reportRejected(ModelRoundRequest request, String reason);
}

/// What is stored of a failed message: the contract code and kind only.
class LoopError {
  const LoopError({required this.code, required this.kind, this.retryAfterSec});

  final String code;
  final String kind;
  final int? retryAfterSec;
}

/// A call of a finished round, to be stored as a tool row.
class CardDraft {
  const CardDraft({
    required this.call,
    this.needsConfirm = false,
    this.confirmAskReason,
    this.terminal,
    this.isSource = false,
  }) : assert(terminal == null || !needsConfirm),
       assert(confirmAskReason == null || needsConfirm);

  final ToolCallPart call;
  final bool needsConfirm;

  /// Why confirmation was required when not plain Ask mode.
  final ConfirmAskReason? confirmAskReason;

  /// When set, the row is stored directly in this terminal state (`skipped` or
  /// `error`) with its error result [text], and (when [limit]) the limit error
  /// part and stored error.
  final ({AiMessageState state, String text, bool limit})? terminal;

  /// Whether [call] belongs to the `onlineSources` group (terminal inserts get
  /// an explicit empty [SentPart]).
  final bool isSource;
}

class RoundCommit {
  const RoundCommit({required this.cardIds, required this.blobTooLarge});

  /// The ids of the stored tool rows, in the order of the drafts.
  final List<int> cardIds;

  /// The provider blob was over its cap; the turn is flattened at its end.
  final bool blobTooLarge;
}

/// A write went over a size cap (the row is marked `error(too_large)`).
class LoopStoreTooLarge implements Exception {
  const LoopStoreTooLarge(this.what);

  final String what;

  @override
  String toString() => 'LoopStoreTooLarge: $what';
}

/// How [LoopStore.startCall] ended.
enum CallStart { started, moved, readOnly, notApproved }

/// The conversation store as the loop uses it. `data/loop_store_adapter.dart`
/// implements it on `ConversationStore`.
abstract interface class LoopStore {
  Future<AiConversation?> conversation(int id);

  /// Every row of the conversation in `seq` order, with blob text. Only the
  /// model input needs this: it can be megabytes.
  Future<List<HistoryRow>> history(int conversationId);

  /// The latest turn (its user message and what followed), without blobs;
  /// empty when the chat has no user message. Every loop decision reads this.
  Future<List<HistoryRow>> latestTurn(int conversationId);

  /// The tool rows of the whole chat still `pending` or `allowed`. A read
  /// issued after an [approve] or deny write returned must see that write and
  /// return after the caller's continuation ran (the loop relies on this
  /// write-before-read ordering to drop answers it is about to skip).
  Future<List<AiMessage>> openCards(int conversationId);

  /// All stored `SentPart`s of the conversation in `seq` order, without
  /// reading provider blobs.
  Future<List<SentPart>> sentParts(int conversationId);

  /// `allowed -> running` in one step. A write is refused while the chat is
  /// read-only, or in ask mode without a stored approval hash; the permission
  /// is read in the same step.
  Future<CallStart> startCall(int messageId, {required bool write});

  /// Appends a user message; returns its id.
  Future<int> appendUser(int conversationId, List<AiPart> parts);

  /// Appends the streaming assistant message of a round, only when the newest
  /// row still has `seq == expectedRevision` (the transcript the input was
  /// built from). Returns its id, or null when another write got in first.
  Future<int?> beginRound(
    int conversationId, {
    required int expectedRevision,
    required ChatBinding binding,
  });

  /// False when the message is no longer streaming.
  Future<bool> updateLiveText(int messageId, String text);

  /// Ends a streaming round with its parts, blob and calls in one step; null
  /// when the message was no longer streaming. Throws [LoopStoreTooLarge].
  Future<RoundCommit?> completeRound(
    int messageId, {
    required List<AiPart> parts,
    String? blob,
    List<CardDraft> calls = const [],
  });

  /// Moves a streaming message to `stopped` or `error`.
  Future<bool> endRound(
    int messageId, {
    required AiMessageState to,
    List<AiPart> parts = const [],
    LoopError? error,
  });

  /// Records the plugin version that really ran the round.
  Future<bool> stampPluginVersion(int messageId, int version);

  /// Compare-and-set move of a message; false when it was not in [from].
  /// Throws [LoopStoreTooLarge].
  Future<bool> transition(
    int messageId, {
    required AiMessageState from,
    required AiMessageState to,
    List<AiPart>? parts,
    LoopError? error,
  });

  /// Appends [part] to a `running` tool row (replacing any existing [SentPart]
  /// with the same `callId`), compare-and-set on `state = running`; false when
  /// the row is no longer running. Throws [LoopStoreTooLarge] without mutating
  /// the row when the updated parts exceed the row cap.
  Future<bool> putRunningPart(int messageId, AiPart part);

  /// `pending -> allowed` (the confirm part takes the status, the
  /// [approvalHash] of the call the user saw, and optionally the
  /// [approvedTrackIds] shown on the card); false when the card was not
  /// pending.
  Future<bool> approve(
    int messageId, {
    required String approvalHash,
    List<int>? approvedTrackIds,
  });

  /// Atomically closes every open (`pending` or `allowed`) tool card of
  /// [conversationId] as `skipped`, moves every `running` row of the
  /// conversation to `unknown`, and optionally appends a user message
  /// ([appendUser]) — all in one transaction.
  ///
  /// Open tool rows are re-selected inside the transaction; [skipParts] builds
  /// the replacement parts for each row that carries a [ToolCallPart] (a row
  /// without one, when [skipParts] returns null, or when the encoded skip
  /// parts exceed the row cap, is quarantined with a state-only move). Returns
  /// the appended user message id when [appendUser] is given, or null
  /// otherwise. Throws [LoopStoreTooLarge] without mutating anything when
  /// [appendUser] exceeds the row cap.
  Future<int?> closeOpenCards(
    int conversationId, {
    required List<AiPart>? Function(AiMessage card) skipParts,
    List<AiPart>? appendUser,
  });

  /// Call when a turn ends (flattens it when a blob was too large).
  Future<void> endTurn(int turnId);
}
