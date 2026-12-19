import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/conversation/ai_message.dart';
import '../../domain/conversation/parts.dart' show ConfirmStatus, ToolCallPart;
import '../../domain/loop/card_results.dart'
    show callOf, confirmOf, internalErrorView;
import '../../domain/loop/driver_results.dart';
import '../../domain/loop/loop_state.dart';
import '../../domain/permission.dart';
import '../../domain/tools/item_caps.dart' show turnReadSources;
import '../../state/chat_conversation_providers.dart';
import '../../state/chat_messages_provider.dart';
import '../../state/chat_providers.dart';
import '../../state/chat_session.dart';
import '../../state/chat_view/card_view.dart';
import '../tool_text.dart';
import 'card_texts.dart';
import 'skipped_card.dart';
import 'track_rows_preview.dart';

final _log = Logger('ai.confirm_card');

/// The card of a write the assistant asks to make (Ask mode): what it would
/// do, the songs it touches and [Từ chối] [Cho phép]. Only the card of the
/// latest turn answers; once the user allowed it (the call waits its turn)
/// the card shows no buttons.
class ConfirmCard extends ConsumerStatefulWidget {
  const ConfirmCard({super.key, required this.message});

  final AiMessage message;

  @override
  ConsumerState<ConfirmCard> createState() => _ConfirmCardState();
}

class _ConfirmCardState extends ConsumerState<ConfirmCard> {
  /// An answer is on its way: a second tap (double click, Allow then Deny)
  /// must not send another.
  bool _answering = false;

  @override
  void didUpdateWidget(ConfirmCard old) {
    super.didUpdateWidget(old);
    if (old.message.state != widget.message.state) _answering = false;
  }

  Future<void> _answer(Future<CardAnswer> Function() send) async {
    if (_answering) return;
    setState(() => _answering = true);
    var accepted = false;
    try {
      accepted = await send() == CardAnswer.accepted;
    } on Object catch (e, s) {
      _log.warning('answer failed: ${e.runtimeType}', e, s);
    }
    // An accepted answer moves the card (the state change resets the flag);
    // any other result leaves it open for a new try.
    if (!accepted && mounted) setState(() => _answering = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final message = widget.message;
    final call = callOf(message);
    final pending = message.state == AiMessageState.pending;
    final confirm = confirmOf(message);
    final inLatestTurn = ref.watch(
      chatCardLiveProvider((
        conversationId: message.conversationId,
        seq: message.seq,
      )),
    );
    if (!pending) {
      final session = ref.watch(
        chatSessionProvider.select(
          (s) => s.conversationId == message.conversationId
              ? (
                  runningTools: s.turnState == TurnState.runningTools,
                  saveFailed:
                      s.turnState == TurnState.error &&
                      identical(s.lastView, internalErrorView),
                  hasStopDebt: s.hasStopDebt,
                  recoveryPending: s.recoveryPending,
                )
              : null,
        ),
      );
      if (session?.runningTools != true) {
        final interruption = ref.watch(
          chatMessagesProvider(message.conversationId).select(
            (m) => cardRoundInterruptionOf(
              m.value?.messages ?? const <AiMessage>[],
              message,
            ),
          ),
        );
        final saveFailed = inLatestTurn && (session?.saveFailed ?? false);
        final stopFailed = saveFailed && (session?.hasStopDebt ?? false);
        final recoveryPending =
            inLatestTurn && (session?.recoveryPending ?? false);
        final haltedReason = switch (interruption) {
          CardRoundInterruption.priorCall => SkipReason.interrupted,
          CardRoundInterruption.closedWithoutPriorCall =>
            SkipReason.interrupted,
          CardRoundInterruption.none when stopFailed => SkipReason.stopped,
          CardRoundInterruption.none when recoveryPending =>
            SkipReason.interrupted,
          CardRoundInterruption.none when saveFailed => SkipReason.interrupted,
          CardRoundInterruption.none => null,
        };
        if (haltedReason != null) {
          final closedByApp =
              interruption == CardRoundInterruption.closedWithoutPriorCall ||
              (interruption == CardRoundInterruption.none &&
                  !stopFailed &&
                  recoveryPending);
          return buildSkippedActionCard(
            l10n,
            message,
            why: haltedReason,
            closedByApp: closedByApp,
          );
        }
      }
    }
    final live = pending && inLatestTurn;
    final settlementPending =
        live &&
        ref.watch(chatCardSettlementPendingProvider(message.conversationId));
    final approvedScope =
        !pending &&
            confirm?.status == ConfirmStatus.allowed &&
            confirm?.approvedTrackIds != null
        ? confirm!.approvedTrackIds!.toSet()
        : null;
    final previewAsync = call == null
        ? null
        : ref.watch(chatConfirmPreviewProvider(confirmCallOf(call)));
    final preview = previewAsync?.value;
    final previewLoading = previewAsync != null && previewAsync.isLoading;
    final tracks = preview == null
        ? null
        : approvedScope == null
        ? preview.tracks
        : [
            for (final t in preview.tracks)
              if (approvedScope.contains(t.trackId)) t,
          ];

    var request = CardRequest.of(call);
    if (tracks != null) {
      request = request.copyWith(
        count: tracks.length,
        name: request.isPlaylistTool && preview!.summary.isNotEmpty
            ? preview.summary
            : null,
      );
    } else if (approvedScope != null) {
      request = request.copyWith(count: approvedScope.length);
    }
    final id = call?.id;
    final shownTrackIds = tracks == null
        ? null
        : {for (final t in tracks) t.trackId}.toList();
    final rawNewToLibrary = preview?.newToLibrary ?? 0;
    final newToLibrary = rawNewToLibrary <= 0
        ? 0
        : tracks == null
        ? rawNewToLibrary
        : tracks.isEmpty
        ? 0
        : math.min(rawNewToLibrary, tracks.length);
    final permission = ref.watch(
      chatConversationProvider(message.conversationId)
          .select((c) => c.value?.permission),
    );
    final isDestructive = ref.watch(
      aiToolRegistryProvider.select(
        (r) => r.byName(request.tool)?.destructive ?? false,
      ),
    );
    final autoAfterSource =
        confirm != null &&
        permission == AiPermission.auto &&
        isDestructive &&
        ref.watch(
          chatMessagesProvider(message.conversationId).select(
            (m) => _turnHasSourceReadBefore(
              m.value?.messages ?? const <AiMessage>[],
              message,
            ),
          ),
        );
    final reasons = <String>[
      if (newToLibrary > 0) l10n.aiChatCardOnlineToLibrary(newToLibrary),
      if (autoAfterSource) l10n.aiChatCardAutoAfterSource,
    ];
    final controller = ref.read(chatSessionProvider.notifier);
    final tool = toolDisplayName(l10n, request.tool);
    return KActionCard(
      icon: actionIcon(request.tool),
      title: sentenceCase(actionPhrase(l10n, request)),
      subtitle: pending
          ? l10n.aiChatCardNeedsAllow(tool)
          : joinLine([
              confirm == null
                  ? l10n.aiChatCardAutomatic
                  : l10n.aiChatCardAllowedByUser,
              toolGroupLabel(l10n, request.tool),
            ]),
      reason: reasons.isEmpty ? null : reasons.join('\n'),
      body: tracks == null || tracks.isEmpty
          ? null
          : TrackRowsPreview(tracks: tracks),
      readOnly: !live,
      actions: !live || id == null
          ? const []
          : [
              KActionCardAction(
                label: l10n.aiChatCardDeny,
                onPressed: _answering || settlementPending
                    ? null
                    : () => unawaited(_answer(() => controller.deny(id))),
              ),
              KActionCardAction(
                label: l10n.aiChatCardAllow,
                primary: true,
                onPressed: _answering || previewLoading || settlementPending
                    ? null
                    : () => unawaited(
                        _answer(
                          () => controller.allow(
                            id,
                            shownTrackIds: shownTrackIds,
                          ),
                        ),
                      ),
              ),
            ],
    );
  }
}

/// Whether the turn containing [target] already read an online source before
/// [target], matching the Auto-mode destructive-write confirm gate in
/// `ModelRound._storeReply`.
bool _turnHasSourceReadBefore(List<AiMessage> messages, AiMessage target) {
  var userSeq = -1;
  var lastAssistantSeq = -1;
  for (final m in messages) {
    if (m.seq >= target.seq) continue;
    if (m.role == AiMessageRole.user && m.seq > userSeq) {
      userSeq = m.seq;
    } else if (m.role == AiMessageRole.assistant && m.seq > lastAssistantSeq) {
      lastAssistantSeq = m.seq;
    }
  }
  final sameRoundAssistant = lastAssistantSeq > userSeq ? lastAssistantSeq : -1;
  for (final m in messages) {
    if (m.seq < userSeq || m.seq >= target.seq) continue;
    if (m.role == AiMessageRole.user) {
      if (turnReadSources(m.parts)) return true;
    } else if (m.role == AiMessageRole.tool) {
      if (turnReadSources(m.parts)) return true;
      if (sameRoundAssistant >= 0 &&
          m.seq > sameRoundAssistant &&
          m.parts.whereType<ToolCallPart>().any((c) => isSourceTool(c.name))) {
        return true;
      }
    }
  }
  return false;
}
