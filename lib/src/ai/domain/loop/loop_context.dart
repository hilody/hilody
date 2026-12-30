import '../conversation/ai_conversation.dart';
import '../conversation/ai_message.dart';
import '../conversation/parts.dart';
import '../input/history_turns.dart';
import '../settings/tool_groups.dart';
import '../tools/item_caps.dart';
import '../tools/tool_env.dart';
import 'loop_actions.dart';
import 'loop_ports.dart';

/// The conversation as one loop step read it.
class LoopSnapshot {
  const LoopSnapshot({
    required this.conversation,
    required this.turn,
    required this.revision,
  });

  final AiConversation conversation;

  /// The latest turn, without provider blobs; null while the conversation has
  /// no user message.
  final HistoryTurn? turn;

  /// The `seq` of the newest row: what the next round's append compares.
  final int revision;

  LoopTranscript? get transcript => turn == null
      ? null
      : LoopTranscript(
          turnId: turn!.user.message.id,
          rows: [for (final r in turn!.rows) r.message],
        );

  /// The user row's parts (carrying any flattened source-usage aggregate), the
  /// call parts and the tool rows' parts of the turn, for item usage.
  Iterable<AiPart> get turnParts => [
    if (turn != null) ...turn!.user.message.parts,
    for (final r in turn?.rows ?? const <HistoryRow>[]) ...r.message.parts,
  ];
}

/// State and ports the driver, the round and the tool batch share. One per
/// conversation.
class LoopContext {
  LoopContext({
    required this.conversationId,
    required this.store,
    required this.runner,
    required this.env,
    required this.now,
    required this.toolTimeout,
    required this.writeGrace,
    required this.newBoundary,
    required this.report,
    required this.emitLive,
    required this.liveFlushInterval,
  });

  final int conversationId;
  final LoopStore store;
  final ModelRoundRunner runner;
  final LoopEnvironment env;
  final DateTime Function() now;
  final Duration toolTimeout;
  final Duration writeGrace;
  final String Function() newBoundary;
  final void Function(Object error, StackTrace stack) report;
  final void Function(int messageId, String text) emitLive;
  final Duration liveFlushInterval;

  /// The user asked to stop the turn.
  bool stopRequested = false;

  /// Whether any timed-out write future in this app run is still pending past
  /// its grace window. While true, new writes are skipped instead of running
  /// alongside the detached write.
  bool get hasDetachedWrites => env.detachedWrites.hasPending;

  /// Tracks a timed-out write [pending] past the grace window until it settles,
  /// reporting any late error.
  void trackDetachedWrite(Future<Object?> pending) {
    env.detachedWrites.track(pending, onError: report);
  }

  /// Reads the conversation; null when it is gone.
  Future<LoopSnapshot?> snapshot() async {
    final conversation = await store.conversation(conversationId);
    if (conversation == null) return null;
    final rows = await store.latestTurn(conversationId);
    final turns = groupTurns(rows);
    return LoopSnapshot(
      conversation: conversation,
      turn: turns.isEmpty ? null : turns.last,
      revision: rows.isEmpty ? 0 : rows.last.message.seq,
    );
  }

  /// What the assistant changed in the latest turn, from stored rows.
  Future<TurnItemUsage> turnUsage() async {
    final snap = await snapshot();
    return snap == null
        ? TurnItemUsage.none
        : TurnItemUsage.fromParts(snap.turnParts);
  }

  /// App-issued source handles collected from every stored `SentPart` of this
  /// conversation.
  Future<SourceRefs> sourceRefs() async =>
      SourceRefs.fromParts(await store.sentParts(conversationId));

  /// Whether [call] names a registered online-sources tool.
  bool isSourceCall(ToolCallPart call) =>
      env.registry.byName(call.name)?.group == AiToolGroup.onlineSources;

  /// The stored message of [cardId] in the latest turn, if any.
  AiMessage? cardById(LoopSnapshot snap, int cardId) {
    for (final r in snap.turn?.rows ?? const <HistoryRow>[]) {
      if (r.message.id == cardId) return r.message;
    }
    return null;
  }

  /// The assistant row whose round [card] belongs to: the newest assistant
  /// row before it.
  AiMessage? roundOf(LoopSnapshot snap, AiMessage card) {
    AiMessage? found;
    for (final r in snap.turn?.rows ?? const <HistoryRow>[]) {
      if (r.message.seq >= card.seq) break;
      if (r.message.role == AiMessageRole.assistant) found = r.message;
    }
    return found;
  }
}

/// The binding of the plugin and model a round runs with.
ChatBinding bindingOf(LoopPlugin plugin) => ChatBinding(
  installId: plugin.installId,
  installGeneration: plugin.installGeneration,
  pluginVersion: plugin.version,
  model: plugin.model,
);
