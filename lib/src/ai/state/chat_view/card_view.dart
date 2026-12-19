import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/conversation/ai_message.dart';
import '../../domain/conversation/parts.dart';
import '../../domain/loop/card_results.dart'
    show internalErrorView, isInterruptedBarrier, isTooLargeRow;
import '../../domain/loop/loop_state.dart';
import '../../domain/output/chat_outcome.dart';
import '../../domain/tools/ai_tool.dart';
import '../chat_messages_provider.dart';
import '../chat_providers.dart';
import '../chat_session.dart';
import '../chat_session_env.dart';
import 'message_view.dart';

final _log = Logger('ai.card_view');

/// The clock the cards read (countdowns, "Thử lại lúc"); tests replace it.
final chatCardClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Where a card sits in its conversation.
typedef ChatCardPosition = ({int conversationId, int seq});

/// The newest user message and the newest turn row (user, assistant, error or
/// tool) of the loaded window. Event rows (a plugin or model switch line) are
/// not a turn: a card stays live after one. The window is always a suffix of the conversation, so a card is older than a
/// user message exactly when that message is in it.
typedef ChatTurnEdges = ({int latestUserSeq, int newestSeq});

final chatTurnEdgesProvider = Provider.autoDispose.family<ChatTurnEdges, int>((
  ref,
  conversationId,
) {
  return ref.watch(
    chatMessagesProvider(
      conversationId,
    ).select((messages) => turnEdgesOf(messages.value?.messages ?? const [])),
  );
});

/// The edges of [messages] (oldest first); -1 when there is none.
ChatTurnEdges turnEdgesOf(List<AiMessage> messages) {
  var user = -1;
  var newestTool = -1;
  AiMessage? newestNonTool;
  for (final m in messages) {
    if (m.role == AiMessageRole.event) continue;
    if (m.role == AiMessageRole.user && m.seq > user) user = m.seq;
    if (m.role == AiMessageRole.tool) {
      if (m.seq > newestTool) newestTool = m.seq;
    } else if (newestNonTool == null || m.seq > newestNonTool.seq) {
      newestNonTool = m;
    }
  }
  final nonToolSeq = newestNonTool?.seq ?? -1;
  // A terminal too-large assistant stays the live card across trailing tool
  // rows from its round (before and after flattening) until superseded by a
  // later user or assistant row.
  final newest =
      newestTool > nonToolSeq &&
          !(newestNonTool != null && isTooLargeRow(newestNonTool))
      ? newestTool
      : nonToolSeq;
  return (latestUserSeq: user, newestSeq: newest);
}

/// Whether the card at [position] belongs to the latest turn. Only such a
/// card has live actions (retry, countdown, settings, replay); an older one
/// reads as history.
final chatCardLiveProvider = Provider.autoDispose
    .family<bool, ChatCardPosition>((ref, position) {
      final edges = ref.watch(chatTurnEdgesProvider(position.conversationId));
      return position.seq > edges.latestUserSeq;
    });

/// The trailing recovery notice for the newest turn of [conversationId], or
/// null when none applies.
final chatTurnNoticeProvider = Provider.autoDispose
    .family<TurnNoticeKind?, int>((ref, conversationId) {
      final messages = ref.watch(
        chatMessagesProvider(conversationId)
            .select((m) => m.value?.messages ?? const <AiMessage>[]),
      );
      final session = ref.watch(chatSessionProvider);
      final isOpen = session.conversationId == conversationId;
      final saveFailed =
          isOpen &&
          session.turnState == TurnState.error &&
          identical(session.lastView, internalErrorView);
      return turnNoticeOf(
        messages,
        runningTools: isOpen && session.turnState == TurnState.runningTools,
        streaming: isOpen && session.turnState == TurnState.streaming,
        saveFailed: saveFailed,
        hasStopDebt: isOpen && session.hasStopDebt,
        recoveryPending: isOpen && session.recoveryPending,
        liveSaveFailed: isOpen && session.liveSaveFailed,
      );
    });

/// Whether [conversationId] has a failed uncommitted user Stop or pending
/// restart recovery, so confirmation cards must keep Allow / Deny disabled
/// until it settles.
final chatCardSettlementPendingProvider = Provider.autoDispose
    .family<bool, int>((ref, conversationId) {
      return ref.watch(
        chatSessionProvider.select(
          (s) =>
              s.conversationId == conversationId &&
              (s.recoveryPending ||
                  (s.hasStopDebt &&
                      s.turnState == TurnState.error &&
                      identical(s.lastView, internalErrorView))),
        ),
      );
    });

/// Whether [message]'s round has an interrupted call or barrier sibling, used
/// by `SkippedCard` and `ConfirmCard` to pick the right reason/look.
enum CardRoundInterruption {
  /// No interruption barrier in the round (or no round context).
  none,

  /// A card in the round started and lost its outcome (unknown/error without
  /// result, or running while not executing tools), or was skipped as
  /// interrupted alongside such a card.
  priorCall,

  /// The round has a preceding assistant and no prior interrupted call (e.g.,
  /// D5/D6 restart recovery on unstarted allowed cards).
  closedWithoutPriorCall,
}

/// Classifies the round surrounding [message] in [messages].
CardRoundInterruption cardRoundInterruptionOf(
  List<AiMessage> messages,
  AiMessage message,
) {
  final round = roundCardsOf(messages, message);
  if (round == null) return CardRoundInterruption.none;
  if (hasInterruptedCallInRound(round)) {
    return CardRoundInterruption.priorCall;
  }
  if (round.any(isInterruptedBarrier)) {
    return CardRoundInterruption.closedWithoutPriorCall;
  }
  return CardRoundInterruption.none;
}

/// The live outcome of the round that just failed, for the newest message
/// only: it knows more than the stored error (the host a network card names,
/// a busy or timeout card the store keeps as a plain server error). Null
/// after a reload or for any older message.
final chatLiveOutcomeProvider = Provider.autoDispose
    .family<ChatOutcomeView?, ChatCardPosition>((ref, position) {
      final session = ref.watch(chatSessionProvider);
      final view = session.lastView;
      if (view == null || session.conversationId != position.conversationId) {
        return null;
      }
      final edges = ref.watch(chatTurnEdgesProvider(position.conversationId));
      return position.seq == edges.newestSeq ? view : null;
    });

/// The first host a plugin declared at install: the one a network or
/// permission card names. Null when the plugin is gone or declared none.
final chatCardHostProvider = FutureProvider.autoDispose.family<String?, String>(
  (ref, installId) async {
    final rows = ref.read(pluginRowsProvider);
    final row = await rows.liveById(installId);
    final hosts = row == null ? null : rows.manifestOf(row)?.hosts;
    return hosts == null || hosts.isEmpty ? null : hosts.first;
  },
);

/// The display name of the installed chat plugin [installId], or null when
/// it is not installed.
final chatCardPluginNameProvider = Provider.autoDispose
    .family<String?, String?>((ref, installId) {
      if (installId == null) return null;
      final plugins = ref.watch(chatPluginsProvider).value;
      if (plugins == null) return null;
      for (final p in plugins) {
        if (p.installId == installId) return p.name;
      }
      return null;
    });

/// A write call, enough to ask its tool for the card's preview again.
typedef ConfirmCall = ({String name, String argsJson});

/// The key of [call]'s preview.
ConfirmCall confirmCallOf(ToolCallPart call) =>
    (name: call.name, argsJson: jsonEncode(call.args ?? const {}));

/// What a confirmation card lists: the songs the call would change and the
/// name it carries (a playlist). It asks the tool again against the library as
/// it is now (the stored call holds ids only); null when the tool is gone or
/// refuses, and the card then shows what the call itself says.
final chatConfirmPreviewProvider = FutureProvider.autoDispose
    .family<ToolPreview?, ConfirmCall>((ref, call) async {
      final tool = ref.read(aiToolRegistryProvider).byName(call.name);
      final args = jsonDecode(call.argsJson);
      if (tool == null || args is! Map<String, Object?>) return null;
      try {
        final preview = await tool.describe(args, sessionToolEnv(ref));
        return preview?.refusal == null ? preview : null;
      } on Object catch (e, st) {
        // The card still shows the call as stored; Allow runs the tool,
        // which checks everything again.
        _log.warning('preview failed: ${e.runtimeType}', e, st);
        return null;
      }
    });
