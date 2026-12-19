import '../conversation/ai_message.dart';
import '../conversation/parts.dart';
import '../permission.dart';
import '../tools/ai_tool.dart';
import 'card_results.dart';
import 'loop_context.dart';
import 'may_execute.dart';

/// Outcome of [CardAnswers.answer]: whether the compare-and-set won, lost to
/// another writer ([moved]), or threw ([failed]).
enum AnswerWrite { won, moved, failed }

/// Answers the tool cards of the latest turn without running them (deny,
/// expire, skip). Every move is a compare-and-set, so a card another caller
/// moved first is left alone.
class CardAnswers {
  const CardAnswers(this.ctx);

  final LoopContext ctx;

  /// The pending card of call [callId] in the newest round, with the
  /// snapshot it was read from.
  Future<(LoopSnapshot, AiMessage, ToolCallPart)?> pendingCard(
    String callId,
  ) async {
    final snap = await ctx.snapshot();
    final transcript = snap?.transcript;
    final last = transcript?.assistants.lastOrNull;
    if (snap == null || transcript == null || last == null) return null;
    for (final card in transcript.cardsOf(last)) {
      final call = callOf(card);
      if (call != null &&
          call.id == callId &&
          card.state == AiMessageState.pending) {
        return (snap, card, call);
      }
    }
    return null;
  }

  /// Re-reads the single open card [id] from `openCards` (only called after a
  /// lost compare-and-set, never after a store failure).
  Future<AiMessage?> openCardById(int id) async {
    for (final card in await ctx.store.openCards(ctx.conversationId)) {
      if (card.id == id) return card;
    }
    return null;
  }

  /// Moves a pending or allowed card to `skipped` with [text] as its result;
  /// its confirm part (if any) takes [status] and [reason].
  Future<AnswerWrite> answer(
    AiMessage card,
    ToolCallPart call,
    String text,
    ConfirmStatus status, {
    String? reason,
  }) async {
    try {
      final won = await ctx.store.transition(
        card.id,
        from: card.state,
        to: AiMessageState.skipped,
        parts: skippedParts(
          card,
          call,
          text,
          status: status,
          reason: reason,
          isSource: ctx.isSourceCall(call),
        ),
      );
      return won ? AnswerWrite.won : AnswerWrite.moved;
    } on Object catch (e, s) {
      ctx.report(e, s);
      return AnswerWrite.failed;
    }
  }

  /// Moves a pending or allowed card without a call part to `skipped`,
  /// leaving its parts unchanged so it never stays open.
  Future<AnswerWrite> _quarantine(AiMessage card) async {
    try {
      final won = await ctx.store.transition(
        card.id,
        from: card.state,
        to: AiMessageState.skipped,
      );
      return won ? AnswerWrite.won : AnswerWrite.moved;
    } on Object catch (e, s) {
      ctx.report(e, s);
      return AnswerWrite.failed;
    }
  }

  Future<AnswerWrite> _expireOne(AiMessage card) {
    final call = callOf(card);
    if (call == null) return _quarantine(card);
    return answer(card, call, expiredText, ConfirmStatus.expired);
  }

  /// Marks the cards [ids] of [snap] expired. A card missing its call part is
  /// quarantined with a state-only move to `skipped` (parts unchanged).
  /// Re-reads via `openCards` only on a lost compare-and-set
  /// ([AnswerWrite.moved]), never on a store failure. Returns false when a
  /// store operation failed or a pending card stayed open.
  Future<bool> expire(LoopSnapshot snap, List<int> ids) async {
    for (final id in ids) {
      final card = ctx.cardById(snap, id);
      if (card == null) continue;
      final first = await _expireOne(card);
      if (first == AnswerWrite.won) continue;
      if (first == AnswerWrite.failed) return false;
      final AiMessage? fresh;
      try {
        fresh = await openCardById(id);
      } on Object catch (e, s) {
        ctx.report(e, s);
        return false;
      }
      if (fresh == null || fresh.state != AiMessageState.pending) continue;
      final second = await _expireOne(fresh);
      if (second == AnswerWrite.failed) return false;
      if (second == AnswerWrite.moved) {
        final AiMessage? still;
        try {
          still = await openCardById(id);
        } on Object catch (e, s) {
          ctx.report(e, s);
          return false;
        }
        if (still != null && still.state == AiMessageState.pending) {
          return false;
        }
      }
    }
    return true;
  }

  /// Skips every `allowed` card of the conversation with bare [text], leaving
  /// `pending` cards approvable (switch / dispose cleanup). [onRead] gets the
  /// open cards right after the read, before any is answered. Returns false
  /// when a store write failed.
  Future<bool> skipAllowed(
    String text,
    ConfirmStatus status, {
    void Function(List<AiMessage> open)? onRead,
  }) async {
    final open = await ctx.store.openCards(ctx.conversationId);
    onRead?.call(open);
    for (final card in open) {
      if (card.state != AiMessageState.allowed) continue;
      final call = callOf(card);
      if (call == null) {
        if (await _quarantine(card) == AnswerWrite.failed) return false;
        continue;
      }
      if (await answer(card, call, text, status) == AnswerWrite.failed) {
        return false;
      }
    }
    return true;
  }

  /// The chat is read-only now: write calls of the newest round that are
  /// still pending or allowed-not-run are denied at once.
  Future<void> denyOpenWrites() async {
    try {
      final snap = await ctx.snapshot();
      final transcript = snap?.transcript;
      if (snap == null || transcript == null) return;
      if (snap.conversation.permission != AiPermission.readOnly) return;
      final last = transcript.assistants.lastOrNull;
      if (last == null) return;
      for (final card in transcript.cardsOf(last)) {
        final open =
            card.state == AiMessageState.pending ||
            card.state == AiMessageState.allowed;
        final call = callOf(card);
        final tool = call == null ? null : ctx.env.registry.byName(call.name);
        if (!open || call == null || tool?.risk != ToolRisk.write) continue;
        final res = await answer(
          card,
          call,
          notAllowedNowText(ExecRefusal.readOnly),
          ConfirmStatus.denied,
          reason: ExecRefusal.readOnly.code,
        );
        if (res == AnswerWrite.failed) return;
        if (res == AnswerWrite.moved) {
          final fresh = await openCardById(card.id);
          final freshCall = fresh == null ? null : callOf(fresh);
          if (fresh != null &&
              freshCall != null &&
              (fresh.state == AiMessageState.pending ||
                  fresh.state == AiMessageState.allowed)) {
            if (await answer(
                  fresh,
                  freshCall,
                  notAllowedNowText(ExecRefusal.readOnly),
                  ConfirmStatus.denied,
                  reason: ExecRefusal.readOnly.code,
                ) ==
                AnswerWrite.failed) {
              return;
            }
          }
        }
      }
    } on Object catch (e, s) {
      ctx.report(e, s);
    }
  }
}
