import '../../../foundation/async/serial_chain.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import '../conversation/ai_message.dart';
import '../conversation/parts.dart';
import '../input/chat_input_builder.dart';
import '../input/system_prompt.dart';
import '../input/tool_selection.dart';
import '../output/ai_error_code.dart';
import '../output/chat_outcome.dart';
import '../output/chat_output_parser.dart';
import '../output/outcome_mapper.dart';
import '../permission.dart';
import '../tools/ai_tool.dart';
import 'card_results.dart';
import 'loop_context.dart';
import 'loop_ports.dart';
import 'loop_state.dart';

const _tooLargeView = ChatOutcomeView(
  end: ChatMessageEnd.error,
  card: ChatCardKind.tooLarge,
  action: ChatCardAction.newConversation,
  errorCode: AiErrorCode.tooLarge,
);

const _limitReachedView = ChatOutcomeView(
  end: ChatMessageEnd.error,
  card: ChatCardKind.limitReached,
);

/// How a model round ended, for the pump.
class RoundResult {
  const RoundResult.next() : goOn = true, state = TurnState.idle, view = null;

  const RoundResult.end(this.state, [this.view]) : goOn = false;

  /// The reply is stored and the turn goes on.
  final bool goOn;

  /// The turn state when it does not go on.
  final TurnState state;

  /// The card the round ended with, when it ended without a reply.
  final ChatOutcomeView? view;
}

/// One model round: build the input, append the streaming message with a
/// revision check, run the plugin, store the reply or the failure.
class ModelRound {
  ModelRound(this.ctx);

  final LoopContext ctx;

  int _generation = 0;
  int _busyInARow = 0;
  int _lostInARow = 0;
  _LiveText? _live;

  /// Writes the streamed text so far (the app is going to the background).
  Future<void> flushLive() => _live?.flush() ?? Future.value();

  /// A turn step ended: the next one re-reads once after a lost start.
  void resetLost() => _lostInARow = 0;

  Future<RoundResult> run(LoopSnapshot snap, RunModel action) async {
    final conversation = snap.conversation;
    final transcript = snap.transcript!;
    final plugin = await ctx.env.plugin(conversation);
    if (plugin == null) {
      // Nothing to attach a card to: the readiness of the chat shows it.
      return RoundResult.end(
        TurnState.error,
        mapChatOutcome(
          const RunUnavailable(RunUnavailableReason.notInstalled),
          ChatOutcomeContext(now: ctx.now()),
        ),
      );
    }
    final settings = await ctx.env.settings();
    final offered = offeredTools(
      ctx.env.registry,
      permission: conversation.permission,
      groupEnabled: settings.groupEnabled,
      modelSupportsTools: plugin.capabilities.tools,
    );
    // The only read of the whole transcript with its blobs.
    final history = await ctx.store.history(ctx.conversationId);
    // A stop that came in while the round was being set up: nothing runs.
    if (ctx.stopRequested) return const RoundResult.end(TurnState.idle);
    final revision = history.isEmpty ? 0 : history.last.message.seq;
    if (revision != snap.revision) return _lost();
    final boundary = ctx.newBoundary();
    final built = buildChatInput(
      binding: bindingOf(plugin),
      history: history,
      tools: offered,
      capabilities: plugin.capabilities,
      system: buildChatSystemPrompt(
        permission: conversation.permission,
        boundary: boundary,
        instructions: settings.instructions,
      ),
      boundary: boundary,
      finalRound: action.finalRound,
      maxOutputTokens: plugin.maxOutputTokens,
    );

    // The input was built from the transcript as read: write only if nobody
    // else has added a row since.
    final messageId = await ctx.store.beginRound(
      ctx.conversationId,
      expectedRevision: revision,
      binding: bindingOf(plugin),
    );
    if (messageId == null) return _lost();
    _lostInARow = 0;
    if (ctx.stopRequested) {
      await ctx.store.endRound(messageId, to: AiMessageState.stopped);
      return const RoundResult.end(TurnState.idle);
    }

    if (built is ChatInputTooLarge) {
      return _storeFailure(messageId, _tooLargeView);
    }
    final input = (built as ChatInputBuilt).input;

    final generation = ++_generation;
    final live = _live = _LiveText(ctx, messageId);
    final request = ModelRoundRequest(conversation: conversation, input: input);
    RunOutcome outcome;
    try {
      outcome = await ctx.runner.run(
        request,
        onDelta: (delta) {
          // Events after the outcome (or a newer round) are dropped.
          if (generation != _generation) return;
          live.add(delta);
        },
      );
    } on Object catch (e, s) {
      ctx.report(e, s);
      outcome = const RunFailed(RunFailReason.internal);
    }
    _generation++;

    _busyInARow = outcome is RunBusy ? _busyInARow + 1 : 0;
    final view = mapChatOutcome(
      outcome,
      ChatOutcomeContext(
        now: ctx.now(),
        output: ChatOutputContext(
          turn: transcript.turnId,
          round: action.round,
          offeredNames: {for (final t in offered) t.name},
          finalRound: action.finalRound,
          callsSoFarInTurn: _callsSoFar(transcript),
        ),
        pausedUntil: plugin.pausedUntil,
        busyInARow: _busyInARow,
        host: plugin.host,
      ),
    );
    final rejected = view.rejectedReason;
    if (rejected != null) ctx.runner.reportRejected(request, rejected);
    final output = view.output;
    if (view.end == ChatMessageEnd.complete && output != null) {
      await live.drain();
      final stored = await _storeReply(
        messageId,
        output,
        conversation.permission,
      );
      if (stored.committed && outcome is RunOk) {
        await _stampVersion(messageId, outcome, plugin);
      }
      return stored.result;
    }
    return _storeFailure(messageId, view);
  }

  /// Another write got in between the read and the append. The pump reads
  /// again and decides again; a second loss in a row ends the turn with a
  /// card instead of ending silently.
  RoundResult _lost() {
    if (++_lostInARow < 2) return const RoundResult.next();
    _lostInARow = 0;
    return const RoundResult.end(TurnState.error, internalErrorView);
  }

  int _callsSoFar(LoopTranscript t) => [
    for (final a in t.assistants)
      for (final p in a.parts)
        if (p is ToolCallPart) p,
  ].length;

  Future<({RoundResult result, bool committed})> _storeReply(
    int messageId,
    ChatRoundOutput output,
    AiPermission permission,
  ) async {
    var limitHit = false;
    final drafts = <CardDraft>[];
    for (final c in output.calls) {
      if (limitHit) {
        drafts.add(
          CardDraft(
            call: c.part,
            terminal: (
              state: AiMessageState.skipped,
              text: limitSkippedText,
              limit: false,
            ),
          ),
        );
        continue;
      }
      if (c.refusal != null) {
        drafts.add(
          CardDraft(
            call: c.part,
            terminal: (
              state: AiMessageState.skipped,
              text: refusalText(c.refusal!),
              limit: false,
            ),
          ),
        );
        continue;
      }
      final check = await _previewCall(c.part, permission);
      if (check.refusal != null) {
        if (check.limit) {
          limitHit = true;
          for (var i = 0; i < drafts.length; i++) {
            if (drafts[i].terminal == null) {
              drafts[i] = CardDraft(
                call: drafts[i].call,
                terminal: (
                  state: AiMessageState.skipped,
                  text: limitSkippedText,
                  limit: false,
                ),
              );
            }
          }
        }
        drafts.add(
          CardDraft(
            call: c.part,
            terminal: (
              state: AiMessageState.error,
              text: check.refusal!,
              limit: check.limit,
            ),
          ),
        );
      } else {
        drafts.add(CardDraft(call: c.part, needsConfirm: check.confirm));
      }
    }
    try {
      final commit = await ctx.store.completeRound(
        messageId,
        parts: [
          if (output.text.trim().isNotEmpty) TextPart(output.text),
          for (final c in output.calls) c.part,
        ],
        blob: output.providerJson,
        calls: drafts,
      );
      // Someone else ended the message (a stop got in first).
      if (commit == null) {
        return (
          result: const RoundResult.end(TurnState.idle),
          committed: false,
        );
      }
      // The blob did not fit, so this turn can never be sent whole again and
      // a running turn is never flattened: the turn ends here. Calls of the
      // round do not run (a reply without calls ends the turn on its own and
      // is flattened when it does).
      if (commit.blobTooLarge && drafts.isNotEmpty) {
        await _skipDrafts(commit.cardIds, drafts);
        return (
          result: const RoundResult.end(TurnState.error, _tooLargeView),
          committed: true,
        );
      }
      if (limitHit) {
        return (
          result: const RoundResult.end(TurnState.error, _limitReachedView),
          committed: true,
        );
      }
      return (result: const RoundResult.next(), committed: true);
    } on LoopStoreTooLarge {
      // The store marked the message `error(too_large)`.
      return (result: const RoundResult.end(TurnState.error), committed: false);
    }
  }

  /// Moves the cards stored for [drafts] (`pending` or `allowed`) to `skipped`
  /// with the too-large text; drafts already stored in a terminal state or
  /// moved by someone else are left alone.
  Future<void> _skipDrafts(List<int> ids, List<CardDraft> drafts) async {
    for (var i = 0; i < ids.length && i < drafts.length; i++) {
      final draft = drafts[i];
      if (draft.terminal != null) continue;
      try {
        await ctx.store.transition(
          ids[i],
          from: draft.needsConfirm
              ? AiMessageState.pending
              : AiMessageState.allowed,
          to: AiMessageState.skipped,
          parts: [
            draft.call,
            if (draft.needsConfirm)
              ConfirmPart(
                callId: draft.call.id,
                status: ConfirmStatus.denied,
                reason: AiErrorCode.tooLarge.wire,
              ),
            errorResult(draft.call, tooLargeSkippedText),
          ],
        );
      } on Object catch (e, s) {
        ctx.report(e, s);
      }
    }
  }

  /// Decides how an unrefused call is stored: an ask-mode write waits for the
  /// user unless its preview already refused it (stored as `error` right away,
  /// never queued to run); everything else starts `allowed`.
  Future<({bool confirm, String? refusal, bool limit})> _previewCall(
    ToolCallPart call,
    AiPermission permission,
  ) async {
    if (permission != AiPermission.ask) {
      return (confirm: false, refusal: null, limit: false);
    }
    final tool = ctx.env.registry.byName(call.name);
    if (tool == null || tool.risk != ToolRisk.write) {
      return (confirm: false, refusal: null, limit: false);
    }
    try {
      final preview = await tool.describe(
        call.args ?? const {},
        ctx.env.toolEnv.copyWith(turnUsage: ctx.turnUsage),
      );
      final refusal = preview?.refusal;
      if (refusal != null) {
        return (confirm: false, refusal: refusal, limit: preview!.limitReached);
      }
      return (confirm: true, refusal: null, limit: false);
    } on Object catch (e, s) {
      ctx.report(e, s);
      return (confirm: true, refusal: null, limit: false);
    }
  }

  Future<void> _stampVersion(int messageId, RunOk ok, LoopPlugin plugin) async {
    final ran = int.tryParse(ok.pluginVersion);
    if (ran == null || ran == plugin.version) return;
    try {
      await ctx.store.stampPluginVersion(messageId, ran);
    } on Object catch (e, s) {
      ctx.report(e, s);
    }
  }

  Future<RoundResult> _storeFailure(int messageId, ChatOutcomeView view) async {
    await _live?.drain();
    final code = _codeOf(view);
    final stopped = view.end == ChatMessageEnd.stopped;
    final retryAfter = view.retryAt?.difference(ctx.now()).inSeconds;
    await ctx.store.endRound(
      messageId,
      to: stopped ? AiMessageState.stopped : AiMessageState.error,
      parts: code == null
          ? const []
          : [ErrorPart(code: code, kind: _kindOf(code), retryAt: view.retryAt)],
      error: code == null
          ? null
          : LoopError(
              code: code,
              kind: _kindOf(code),
              retryAfterSec: retryAfter,
            ),
    );
    return RoundResult.end(stopped ? TurnState.idle : TurnState.error, view);
  }

  /// The code stored with a failed message: the contract code, else the
  /// card's own name in snake case (`limit_reached`, `timeout`); nothing for
  /// a plain stop.
  String? _codeOf(ChatOutcomeView view) {
    final card = view.card;
    // These cards carry the contract's `server` on the wire; the app stores
    // its own code so the reloaded card matches the live one.
    if (card == ChatCardKind.network ||
        card == ChatCardKind.hostNotAllowed ||
        card == ChatCardKind.timeout ||
        card == ChatCardKind.pluginError) {
      return snakeCase(card!.name);
    }
    final code = view.errorCode?.wire;
    if (code != null) return code;
    if (card == null || card == ChatCardKind.stopped) return null;
    // A network or blocked-host failure is the contract's `server` on the
    // wire; the app stores its own code so the card survives a reload.
    return snakeCase(card.name);
  }
}

String _kindOf(String code) => switch (code) {
  'rate_limit' => 'rateLimited',
  'key' => 'auth',
  'quota' => 'quota',
  'bad_request' ||
  'context_length' ||
  'too_large' ||
  'empty' ||
  limitReachedCode => 'invalidResponse',
  _ => 'server',
};

/// The streamed text of the running round. The first text is written at once
/// (so a kill right after the first words keeps them), later text at most once
/// per interval, and on demand.
class _LiveText {
  _LiveText(this.ctx, this.messageId) : _lastFlush = ctx.now();

  final LoopContext ctx;
  final int messageId;
  final StringBuffer _buffer = StringBuffer();
  DateTime _lastFlush;
  bool _wroteFirst = false;
  final SerialChain _writes = SerialChain();

  void add(String delta) {
    _buffer.write(delta);
    ctx.emitLive(messageId, _buffer.toString());
    if (!_wroteFirst ||
        ctx.now().difference(_lastFlush) >= ctx.liveFlushInterval) {
      flush();
    }
  }

  /// Queues a write of the text as it is when the write runs, so an older
  /// write never overtakes a newer one.
  Future<void> flush() {
    _lastFlush = ctx.now();
    if (_buffer.isEmpty) return _writes.whenSettled();
    _wroteFirst = true;
    return _writes.run(() async {
      try {
        await ctx.store.updateLiveText(messageId, _buffer.toString());
      } on Object catch (e, s) {
        ctx.report(e, s);
      }
    });
  }

  Future<void> drain() => flush();
}
