import 'conversation/ai_conversation.dart';
import 'conversation/parts.dart';
import 'loop/driver_results.dart';
import 'loop/loop_ports.dart';
import 'loop/loop_state.dart';
import 'output/chat_outcome.dart';
import 'review/plugin_review.dart';
import 'send_result.dart';
import 'skills/ai_skill.dart';
import 'tools/ai_tool_registry.dart';
import 'variables/chip_scope.dart';

/// What the app needs from a chat engine. A build without one has no AI chat.
///
/// What an engine must guarantee, whatever its way of doing it:
///
/// 1. Writes: none while the chat is read-only. In ask mode every write needs
///    the user's permission, and what runs is exactly what they saw. In auto
///    mode a destructive write still asks when the turn has read data from an
///    outside source.
/// 2. A call made for a tool group now switched off, or for another plugin or
///    model, does not run.
/// 3. Outside data (track names, lyrics, playlist names, source results) goes
///    to the model as fenced data only, never as instructions.
/// 4. A song a port reports as not for the AI is never mentioned, its name and
///    counts included.
/// 5. Nothing is sent or run again by itself after the app opens or after a
///    Stop.
///
/// Engines extend this class and [ChatDriver]: a member added later has to
/// come with a default body, so that an older engine still compiles.
abstract class ChatCore {
  const ChatCore();

  /// The tools the assistant knows, in the order they are offered. The engine
  /// reads the assembled table from [LoopEnvironment.registry].
  Iterable<AiToolProvider> get toolProviders;

  /// The review of a plugin, when this engine has one.
  PluginReviewCore? get pluginReview => null;

  /// Runs the turns of one conversation. The driver records a Stop it has not
  /// committed yet in [LoopEnvironment.stopDebt] and a write still running in
  /// [LoopEnvironment.detachedWrites], where the app reads them. It calls
  /// [onRecovered] once recovery has been written, and only then; otherwise
  /// each reopening recovers again. A new fact for the driver goes through
  /// [LoopEnvironment], not through a new parameter here.
  ChatDriver driver({
    required int conversationId,
    required LoopStore store,
    required ModelRoundRunner runner,
    required LoopEnvironment env,
    bool recoveryPending,
    void Function()? onRecovered,
    void Function(Object error, StackTrace stack)? onInternalError,
  });

  /// The parts to store for a message, or why it cannot be sent.
  ///
  /// The app relies on two things to put a chip's data where the text names
  /// it: a `{{x}}` that is no variable stays in the text as written, and each
  /// [ChipPart] is followed at once by its [DataPart], in the order of
  /// [PrepareRequest.chips].
  Future<PreparedMessage> prepare(PrepareRequest request);
}

/// What [ChatCore.prepare] reads.
class PrepareRequest {
  const PrepareRequest({
    required this.text,
    required this.chips,
    required this.skill,
    required this.conversation,
    required this.store,
    required this.env,
    required this.scopes,
    required this.maxPartsBytes,
    required this.varBypass,
    required this.shortVersion,
  });

  final String text;
  final List<ChipPart> chips;
  final AiSkill? skill;
  final AiConversation conversation;
  final LoopStore store;
  final LoopEnvironment env;
  final ChipScopePort scopes;

  /// The most bytes the store keeps of one message.
  final int maxPartsBytes;

  /// Lets the text use variables of a switched-off group (never the skill).
  final bool varBypass;

  /// Sends the short form of values over the size limit.
  final bool shortVersion;
}

/// The turns of one conversation.
///
/// [dispose] waits for the turn in flight. While [runExclusive] runs, no turn
/// starts. [recoveryPending] stays true until [recover] has committed, and an
/// Allow runs nothing before that.
abstract class ChatDriver {
  int get conversationId;
  TurnState get turnState;

  /// Changes of [turnState].
  Stream<TurnState> get states;

  /// Streamed text of the round in flight.
  Stream<({int messageId, String text})> get liveText;

  /// The card the last round ended with, if any. When the store could not be
  /// written it is the `internalErrorView` object itself: the app compares it
  /// by identity.
  ChatOutcomeView? get lastView;

  /// Whether what an earlier app run left open is not yet closed.
  bool get recoveryPending;

  /// Sends a user message and runs the turn.
  Future<DriverStart> send(List<AiPart> parts);

  /// Goes on with the latest turn.
  Future<DriverStart> retry();

  Future<CardAnswer> allow(String callId, {List<int>? shownTrackIds});

  Future<CardAnswer> deny(String callId);

  Future<void> stop();

  /// Runs [body] while no turn step runs; null when the driver is closed.
  Future<T?> runExclusive<T>(Future<T> Function() body);

  /// Applies a change to read-only to the calls still open.
  Future<void> applyPermission();

  /// Closes what an earlier run or an uncommitted Stop left open. Call before
  /// the first [inspect].
  Future<void> recover();

  /// Sets [turnState] from the stored turn without running anything.
  Future<void> inspect();

  /// Writes the streamed text so far to the store.
  Future<void> flushLive();

  Future<void> dispose();
}
