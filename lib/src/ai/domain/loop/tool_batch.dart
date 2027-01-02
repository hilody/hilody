import 'dart:async';

import '../conversation/ai_message.dart';
import '../conversation/parts.dart';
import '../output/chat_output_parser.dart';
import '../permission.dart';
import '../settings/tool_groups.dart';
import '../tools/ai_tool.dart';
import '../tools/item_caps.dart';
import '../tools/write_tool_base.dart';
import 'card_results.dart';
import 'loop_context.dart';
import 'loop_ports.dart';
import 'may_execute.dart';
import 'round_halt.dart';

/// How a [ToolBatch] run ended.
enum BatchEnd {
  /// Every call ran or was skipped without halting the turn.
  done,

  /// A call hit the turn's item limit: remaining calls were skipped and the
  /// turn ends with the limit card.
  limit,

  /// A write timed out: remaining calls were skipped and the turn ends idle.
  halt,

  /// A store transition failed (skip or result write threw): the batch stopped
  /// early and the turn ends in error.
  failed,
}

/// Runs the allowed calls of one round in the model's order, one at a time.
class ToolBatch {
  ToolBatch(this.ctx);

  final LoopContext ctx;

  /// Runs [cards]. Returns [BatchEnd.limit] when a call hit the turn's item
  /// limit, [BatchEnd.halt] when a write timed out (remaining calls are skipped
  /// and the turn ends idle), or [BatchEnd.done] otherwise. After a stop
  /// request a write still checking is cancelled before mutating, one already
  /// writing finishes, and every later call is skipped with the fixed text.
  Future<BatchEnd> run(List<AiMessage> cards) async {
    var end = BatchEnd.done;
    for (final card in cards) {
      switch (end) {
        case BatchEnd.limit:
          if (!await _skip(
            card,
            limitSkippedText,
            from: AiMessageState.allowed,
          )) {
            return BatchEnd.failed;
          }
        case BatchEnd.halt:
          if (!await _skip(
            card,
            writeStillRunningText,
            from: AiMessageState.allowed,
          )) {
            return BatchEnd.failed;
          }
        case BatchEnd.failed:
          return BatchEnd.failed;
        case BatchEnd.done:
          if (ctx.stopRequested) {
            if (!await _skipStopped(card)) {
              return BatchEnd.failed;
            }
          } else {
            end = await _runOne(card);
            if (end == BatchEnd.failed) return BatchEnd.failed;
          }
      }
    }
    return end;
  }

  /// Skips open [cards] (left behind after a failed skip in a halted, limited,
  /// stopped or too-large turn). Re-reads each row from the store first; when a
  /// transition loses its compare-and-set (for example an Allow or read-only
  /// denial committing concurrently), re-reads once and retries if still open.
  /// Returns false when a transition throws or the row stays open.
  Future<bool> skipCards(
    List<AiMessage> cards, {
    required String text,
    String? reason,
  }) async {
    for (final card in cards) {
      var fresh = await _readCard(card.id);
      if (!_isOpen(fresh)) continue;
      final first = await _trySkip(fresh!, text, reason: reason);
      if (first == _SkipAttempt.failed) return false;
      if (first == _SkipAttempt.won) continue;

      // Lost CAS: re-read; if another caller closed it we are done, otherwise
      // retry once from its fresh open state (e.g. pending -> allowed).
      fresh = await _readCard(card.id);
      if (!_isOpen(fresh)) continue;
      final retry = await _trySkip(fresh!, text, reason: reason);
      if (retry == _SkipAttempt.failed) return false;
      if (retry == _SkipAttempt.won) continue;

      // Lost CAS a second time: fail only if the row is still open.
      fresh = await _readCard(card.id);
      if (_isOpen(fresh)) return false;
    }
    return true;
  }

  /// Marks calls left `running` by a run that never stored its result as
  /// `unknown` (what the startup sweep does after a restart). False when a
  /// row could not be moved.
  Future<bool> healRunning(List<AiMessage> cards) async {
    for (final card in cards) {
      try {
        await ctx.store.transition(
          card.id,
          from: AiMessageState.running,
          to: AiMessageState.unknown,
        );
      } on Object catch (e, s) {
        ctx.report(e, s);
        return false;
      }
    }
    return true;
  }

  bool _isOpen(AiMessage? card) =>
      card != null &&
      (card.state == AiMessageState.allowed ||
          card.state == AiMessageState.pending);

  Future<AiMessage?> _readCard(int id) async {
    final snap = await ctx.snapshot();
    return snap == null ? null : ctx.cardById(snap, id);
  }

  Future<bool> _skip(
    AiMessage card,
    String text, {
    String? reason,
    List<AiPart> extra = const [],
    AiMessageState from = AiMessageState.allowed,
  }) async =>
      await _trySkip(card, text, reason: reason, extra: extra, from: from) !=
      _SkipAttempt.failed;

  Future<bool> _skipStopped(AiMessage card) => _skip(
    card,
    stoppedByUserText,
    reason: 'stopped',
    extra: const [ErrorPart(code: batchStoppedCode, kind: 'stopped')],
    from: AiMessageState.allowed,
  );

  Future<_SkipAttempt> _trySkip(
    AiMessage card,
    String text, {
    String? reason,
    List<AiPart> extra = const [],
    AiMessageState? from,
  }) async {
    final call = callOf(card);
    // A row missing its call part cannot build skipped parts: quarantine it
    // with a state-only move (parts unchanged) so it never stays open.
    final parts = call == null
        ? null
        : [
            ...skippedParts(
              card,
              call,
              text,
              reason: reason,
              isSource: ctx.isSourceCall(call),
            ),
            ...extra,
          ];
    try {
      final moved = await ctx.store.transition(
        card.id,
        from: from ?? card.state,
        to: AiMessageState.skipped,
        parts: parts,
      );
      return moved ? _SkipAttempt.won : _SkipAttempt.lost;
    } on Object catch (e, s) {
      ctx.report(e, s);
      return _SkipAttempt.failed;
    }
  }

  Future<bool> _guard(Future<bool> Function() body) async {
    try {
      await body();
      return true;
    } on Object catch (e, s) {
      ctx.report(e, s);
      return false;
    }
  }

  /// Runs one allowed call and returns how the batch should proceed.
  Future<BatchEnd> _runOne(AiMessage listed) async {
    final snap = await ctx.snapshot();
    if (snap == null) return BatchEnd.done;
    final card = ctx.cardById(snap, listed.id);
    // Another caller moved it (a permission switch denied it, say).
    if (card == null || card.state != AiMessageState.allowed) {
      return BatchEnd.done;
    }
    if (ctx.stopRequested) {
      return await _skipStopped(card) ? BatchEnd.done : BatchEnd.failed;
    }
    final call = callOf(card);
    if (call == null) {
      // A row missing its call part cannot run: quarantine it with a
      // state-only move (parts unchanged) so the pump never loops on it.
      return await _guard(
            () => ctx.store.transition(
              card.id,
              from: card.state,
              to: AiMessageState.skipped,
            ),
          )
          ? BatchEnd.done
          : BatchEnd.failed;
    }
    final round = ctx.roundOf(snap, card);
    if (snap.transcript != null) {
      if (snap.transcript!.hitLimit) {
        return await _skip(card, limitSkippedText)
            ? BatchEnd.limit
            : BatchEnd.failed;
      }
      if (round != null) {
        final halt = haltedRoundSkip(snap.transcript!.cardsOf(round));
        if (halt != null) {
          return await _skip(card, halt.text, reason: halt.reason)
              ? BatchEnd.halt
              : BatchEnd.failed;
        }
      }
    }
    final settings = await ctx.env.settings();
    if (ctx.stopRequested) {
      return await _skipStopped(card) ? BatchEnd.done : BatchEnd.failed;
    }
    final tool = ctx.env.registry.byName(call.name);

    final refusal = _storedRefusal(call, tool, settings.maxRounds);
    if (refusal != null) {
      return await _skip(card, refusalText(refusal))
          ? BatchEnd.done
          : BatchEnd.failed;
    }

    final conversation = snap.conversation;
    final plugin = await ctx.env.plugin(conversation);
    if (ctx.stopRequested) {
      return await _skipStopped(card) ? BatchEnd.done : BatchEnd.failed;
    }
    // The Allow is bound to the call the user saw: its hash is stored with
    // the card, so the check holds after a restart too. A card that needed no
    // confirmation has none.
    final confirm = confirmOf(card);
    final approvedHash = confirm?.status == ConfirmStatus.allowed
        ? confirm?.approvalHash
        : null;
    // The words a page or a source wrote stay in the chat, so a destructive
    // write asks after a read of any turn, not only this one.
    var readOutside = turnReadSources(snap.turnParts);
    if (!readOutside &&
        approvedHash == null &&
        conversation.permission == AiPermission.auto &&
        (tool?.destructive ?? false)) {
      final history = await ctx.store.history(ctx.conversationId);
      readOutside = turnReadSources([
        for (final row in history) ...row.message.parts,
      ]);
    }
    final decision = mayExecute(
      call: call,
      tool: tool,
      permission: conversation.permission,
      groupEnabled: settings.groupEnabled,
      round: RoundBinding(
        installId: round?.installId,
        installGeneration: round?.installGeneration,
        model: round?.model,
      ),
      current: plugin == null
          ? null
          : RoundBinding(
              installId: plugin.installId,
              installGeneration: plugin.installGeneration,
              model: plugin.model,
            ),
      modelSupportsTools: plugin?.capabilities.tools ?? false,
      approvedHash: approvedHash,
      turnReadSources: readOutside,
      asked: askedTools(snap.turn?.user.message.parts ?? const []),
    );
    if (decision is ExecRefused) {
      return await _skip(
            card,
            notAllowedNowText(decision.reason),
            reason: decision.reason.code,
          )
          ? BatchEnd.done
          : BatchEnd.failed;
    }

    if (tool!.risk == ToolRisk.write && ctx.hasDetachedWrites) {
      return await _skip(card, writeStillRunningText)
          ? BatchEnd.halt
          : BatchEnd.failed;
    }

    // The permission is checked again in the step that starts the call, so a
    // switch to read-only or ask that committed after the snapshot still wins.
    final started = await ctx.store.startCall(
      card.id,
      write: tool.risk == ToolRisk.write,
    );
    switch (started) {
      case CallStart.moved:
        return BatchEnd.done;
      case CallStart.readOnly:
        return await _skip(
              card,
              notAllowedNowText(ExecRefusal.readOnly),
              reason: ExecRefusal.readOnly.code,
            )
            ? BatchEnd.done
            : BatchEnd.failed;
      case CallStart.notApproved:
        return await _skip(
              card,
              notAllowedNowText(ExecRefusal.notApproved),
              reason: ExecRefusal.notApproved.code,
            )
            ? BatchEnd.done
            : BatchEnd.failed;
      case CallStart.started:
        return _execute(card, call, tool);
    }
  }

  Future<BatchEnd> _execute(
    AiMessage card,
    ToolCallPart call,
    AiTool tool,
  ) async {
    final isWrite = tool.risk == ToolRisk.write;
    if (ctx.stopRequested) {
      final text = isWrite ? writeStoppedBeforeChangeText : stoppedByUserText;
      final parts = [
        ...finishedParts(
          card,
          call,
          errorResult(call, text),
          sent: tool.readsOutside
              ? SentPart(callId: call.id, state: SentState.nothing)
              : null,
        ),
        if (!isWrite) const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
      ];
      return await _guard(
            () => ctx.store.transition(
              card.id,
              from: AiMessageState.running,
              to: AiMessageState.error,
              parts: parts,
            ),
          )
          ? BatchEnd.done
          : BatchEnd.failed;
    }
    var timedOut = false;
    // A Stop that came before the timeout keeps its own wording.
    var stoppedFirst = false;
    var finalizing = false;
    final confirm = confirmOf(card);
    final approvedTrackIds =
        confirm?.status == ConfirmStatus.allowed &&
            confirm?.approvedTrackIds != null
        ? confirm!.approvedTrackIds!.toSet()
        : null;
    SentPart? committedSent;
    var startRefused = false;
    Future<void>? inFlightStart;

    bool isCancelled() => timedOut || ctx.stopRequested || finalizing;

    Future<bool> recordSent(ToolSent sent) async {
      if (isCancelled()) {
        startRefused = true;
        return false;
      }
      final incoming = snapshotSentPart(
        sent.toPart(call.id),
        state: SentState.started,
      );
      final prev = inFlightStart;
      final done = Completer<void>();
      inFlightStart = done.future;
      try {
        if (prev != null) await prev;
        if (isCancelled()) {
          startRefused = true;
          return false;
        }
        final valid = committedSent == null
            ? isValidStartSent(incoming)
            : canExtendStartSent(committedSent!, incoming);
        if (!valid) {
          startRefused = true;
          return false;
        }
        final part = committedSent == null
            ? incoming
            : mergeSentParts(committedSent!, incoming);
        final bool won;
        try {
          won = await ctx.store.putRunningPart(card.id, part);
        } on LoopStoreTooLarge {
          startRefused = true;
          return false;
        } on Object {
          startRefused = true;
          rethrow;
        }
        if (!won || isCancelled()) {
          startRefused = true;
          return false;
        }
        committedSent = part;
        startRefused = false;
        return true;
      } finally {
        if (!done.isCompleted) done.complete();
      }
    }

    SentPart? sentFor(ToolSent? finalSent) {
      final finalPart = finalSent == null
          ? null
          : snapshotSentPart(finalSent.toPart(call.id));
      if (committedSent != null) {
        return finalPart == null
            ? committedSent
            : mergeSentParts(
                committedSent!,
                finalPart,
                capRunsAtPrior: startRefused,
              );
      }
      if (!startRefused && finalPart != null) return finalPart;
      if (tool.readsOutside) {
        // A built-in source tool records every send itself. Any other tool
        // ran here and said nothing, so it may have read outside data.
        return SentPart(
          callId: call.id,
          state:
              tool.source == ToolSource.builtin &&
                  tool.group == AiToolGroup.onlineSources
              ? SentState.nothing
              : SentState.started,
        );
      }
      return startRefused
          ? SentPart(callId: call.id, state: SentState.nothing)
          : null;
    }

    final env = ctx.env.toolEnv.copyWith(
      turnUsage: ctx.turnUsage,
      cancelled: isCancelled,
      approvedTrackIds: approvedTrackIds,
      recordSent: recordSent,
      sourceRefs: ctx.sourceRefs,
      callRowId: card.id,
      now: ctx.now,
    );
    final pending = Future.sync(() => tool.run(call.args ?? const {}, env));
    ToolOutcome? outcome;
    var stillRunning = false;
    try {
      outcome = await pending.timeout(ctx.toolTimeout);
    } on TimeoutException {
      stoppedFirst = ctx.stopRequested;
      timedOut = true;
      if (isWrite) {
        try {
          outcome = await pending.timeout(ctx.writeGrace);
        } on TimeoutException {
          stillRunning = true;
          ctx.trackDetachedWrite(pending);
        } on Object catch (e, s) {
          ctx.report(e, s);
          outcome = const ToolOutcome.error('tool failed');
        }
      } else {
        stillRunning = true;
        unawaited(pending.then<void>((_) {}, onError: ctx.report));
      }
    } on Object catch (e, s) {
      ctx.report(e, s);
      outcome = const ToolOutcome.error('tool failed');
    }

    finalizing = true;
    final AiMessageState to;
    final List<AiPart> parts;
    LoopError? error;
    var limit = false;
    if (stillRunning) {
      // A write that was cut off may still have happened.
      to = isWrite ? AiMessageState.unknown : AiMessageState.error;
      parts = [
        ...finishedParts(
          card,
          call,
          errorResult(call, isWrite ? writeTimedOutText : toolTimedOutText),
          sent: sentFor(null),
        ),
        if (!isWrite && ctx.stopRequested)
          const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
      ];
    } else if (outcome!.limitReached) {
      limit = true;
      to = AiMessageState.error;
      error = const LoopError(code: limitReachedCode, kind: 'invalidResponse');
      parts = [
        ...finishedParts(
          card,
          call,
          errorResult(call, outcome.text),
          sent: sentFor(outcome.sent),
        ),
        const ErrorPart(code: limitReachedCode, kind: 'invalidResponse'),
      ];
    } else if (outcome.isError) {
      final text = isWrite && outcome.text == writeCancelledText
          ? (stoppedFirst
                ? writeStoppedBeforeChangeText
                : timedOut
                ? writeTimedOutBeforeChangeText
                : ctx.stopRequested
                ? writeStoppedBeforeChangeText
                : outcome.text)
          : outcome.text;
      final beforeChange =
          text == writeTimedOutBeforeChangeText ||
          text == writeStoppedBeforeChangeText;
      to = AiMessageState.error;
      parts = [
        ...finishedParts(
          card,
          call,
          errorResult(call, text),
          sent: sentFor(outcome.sent),
        ),
        if (!beforeChange && isWrite && timedOut)
          const ErrorPart(code: batchHaltedCode, kind: 'halted')
        else if (!beforeChange && ctx.stopRequested)
          const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
      ];
    } else {
      to = AiMessageState.done;
      parts = [
        ...finishedParts(
          card,
          call,
          ToolResultPart(
            id: call.id,
            providerId: call.providerId,
            name: call.name,
            content: [TextPart(outcome.text)],
          ),
          done: outcome.done?.toPart(call.id),
          sent: sentFor(outcome.sent),
          webSources: outcome.sources?.toPart(call.id),
        ),
        if (isWrite && timedOut)
          const ErrorPart(code: batchHaltedCode, kind: 'halted')
        else if (ctx.stopRequested)
          const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
      ];
    }
    if (!await _guard(
      () => ctx.store.transition(
        card.id,
        from: AiMessageState.running,
        to: to,
        parts: parts,
        error: error,
      ),
    )) {
      return BatchEnd.failed;
    }
    // A write that settled in the grace with the item limit ends the turn as
    // a limit, so the live card matches the stored `limit_reached` row.
    if (limit) return BatchEnd.limit;
    if (isWrite && timedOut) return BatchEnd.halt;
    return BatchEnd.done;
  }
}

enum _SkipAttempt { won, lost, failed }

final _callRound = RegExp(r'^t\d+-r(\d+)-\d+$');

/// Why a stored call must be answered with an error instead of running: it
/// names no tool, its arguments never parsed, or it came in the final round.
/// Fallback for rows written before refusals were stored at round commit.
ChatCallRefusal? _storedRefusal(
  ToolCallPart call,
  AiTool? tool,
  int maxRounds,
) {
  if (tool == null) return ChatCallRefusal.unknownTool;
  final round = int.tryParse(_callRound.firstMatch(call.id)?.group(1) ?? '');
  if (round != null && round > maxRounds) {
    return ChatCallRefusal.noToolsInThisRound;
  }
  if (call.rawArgs != null) return ChatCallRefusal.rawArguments;
  return null;
}
