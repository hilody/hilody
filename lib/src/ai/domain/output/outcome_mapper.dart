import '../../../plugins/domain/run/run_fault.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import 'ai_error_code.dart';
import 'chat_outcome.dart';
import 'chat_output_parser.dart';

/// Rate-limit wait when neither the script nor the provider named one.
const chatDefaultRateWait = Duration(seconds: 60);

/// The message the runtime gives a request body over its 1 MiB limit.
const _bodyRefusedMarker = 'larger than 1 MiB';

/// How many `RunBusy` in a row (with no stream active) mean the previous
/// turn is stuck.
const chatBusyStuckAfter = 3;

/// Everything besides the outcome the mapping needs.
class ChatOutcomeContext {
  const ChatOutcomeContext({
    required this.now,
    this.output,
    this.pausedUntil,
    this.pluginRowExists = true,
    this.busyInARow = 1,
    this.streamActive = false,
    this.host,
  });

  final DateTime now;

  /// How to read a `RunOk`: the turn, round and tools of the call. Null maps
  /// every `RunOk` as a rejected output.
  final ChatOutputContext? output;

  /// End of the plugin's pause (`PluginPauses.until`), if any.
  final DateTime? pausedUntil;

  /// For `RunCancelled(pluginChanged)`: the plugin row is still installed.
  final bool pluginRowExists;

  /// Consecutive `RunBusy` answers, this one included.
  final int busyInARow;

  /// A stream of this app is running (a busy answer is then expected).
  final bool streamActive;

  /// The plugin's host a network or permission card names.
  final String? host;
}

/// A reply that passed the parser.
final class ChatCompleteView extends ChatOutcomeView {
  const ChatCompleteView(this.output)
    : super(end: ChatMessageEnd.complete, keepStreamedText: false);

  /// The valid reply.
  final ChatRoundOutput output;
}

/// What the parser needs about the round that ran.
class ChatOutputContext {
  const ChatOutputContext({
    required this.turn,
    required this.round,
    required this.offeredNames,
    required this.finalRound,
    this.callsSoFarInTurn = 0,
    this.itemLimit,
  });

  final int turn;
  final int round;
  final Set<String> offeredNames;
  final bool finalRound;
  final int callsSoFarInTurn;
  final ChatItemLimitCheck? itemLimit;
}

/// Maps how a plugin run ended to the message state and the card. Pure: no
/// UI strings, no I/O. The switch has no default, so a new [RunOutcome]
/// variant breaks the build.
ChatOutcomeView mapChatOutcome(RunOutcome outcome, ChatOutcomeContext ctx) =>
    switch (outcome) {
      final RunOk ok => _fromOk(ok, ctx),
      final RunScriptError e => _fromScriptError(e, ctx),
      final RunFailed f => _fromFailed(f, ctx),
      final RunPaused p => ChatOutcomeView(
        end: ChatMessageEnd.error,
        card: ChatCardKind.rateLimited,
        errorCode: AiErrorCode.rateLimit,
        retryAt: p.until,
      ),
      RunBusy() => _fromBusy(ctx),
      final RunNeedsConfig n => ChatOutcomeView(
        end: ChatMessageEnd.blocked,
        card: ChatCardKind.needsConfig,
        titles: n.fieldTitles,
        keepStreamedText: false,
      ),
      final RunUnavailable u => switch (u.reason) {
        RunUnavailableReason.notInstalled => _pluginRemoved(
          ChatMessageEnd.blocked,
        ),
        RunUnavailableReason.packageUnreadable ||
        RunUnavailableReason.noScript => const ChatOutcomeView(
          end: ChatMessageEnd.error,
          card: ChatCardKind.pluginBroken,
          errorCode: AiErrorCode.server,
        ),
      },
      final RunCancelled c => switch (c.reason) {
        RunCancelReason.caller => const ChatOutcomeView(
          end: ChatMessageEnd.stopped,
          card: ChatCardKind.stopped,
        ),
        RunCancelReason.pluginChanged =>
          ctx.pluginRowExists
              ? const ChatOutcomeView(
                  end: ChatMessageEnd.stopped,
                  card: ChatCardKind.pluginUpdated,
                )
              : _pluginRemoved(ChatMessageEnd.stopped),
      },
    };

ChatOutcomeView _pluginRemoved(ChatMessageEnd end) => ChatOutcomeView(
  end: end,
  card: ChatCardKind.pluginRemoved,
  keepStreamedText: end != ChatMessageEnd.blocked,
);

ChatOutcomeView _fromBusy(ChatOutcomeContext ctx) {
  final stuck = ctx.busyInARow >= chatBusyStuckAfter && !ctx.streamActive;
  return ChatOutcomeView(
    end: ChatMessageEnd.error,
    card: stuck
        ? ChatCardKind.previousTurnStuck
        : ChatCardKind.previousTurnBusy,
    errorCode: AiErrorCode.server,
    keepStreamedText: false,
  );
}

ChatOutcomeView _fromOk(RunOk ok, ChatOutcomeContext ctx) {
  final out = ctx.output;
  final result = out == null
      ? const ChatOutputRejected('no parse context')
      : parseChatOutput(
          ok.outputJson,
          turn: out.turn,
          round: out.round,
          offeredNames: out.offeredNames,
          finalRound: out.finalRound,
          callsSoFarInTurn: out.callsSoFarInTurn,
          itemLimit: out.itemLimit,
        );
  switch (result) {
    case ChatOutputOk(:final output):
      // A filtered answer with nothing in it would leave an empty turn.
      if (output.finish == ChatFinish.blocked &&
          output.text.trim().isEmpty &&
          output.calls.isEmpty) {
        return const ChatOutcomeView(
          end: ChatMessageEnd.error,
          card: ChatCardKind.blocked,
          errorCode: AiErrorCode.blocked,
        );
      }
      // A caught fetch failure or a 429 never discards a good answer.
      return ChatCompleteView(output);
    case ChatOutputLimit(:final limit):
      return ChatOutcomeView(
        end: ChatMessageEnd.error,
        card: ChatCardKind.limitReached,
        limit: limit,
      );
    case ChatOutputRejected(:final reason):
      final fault = classifyFault(ok);
      final view = fault == null ? _badRequest() : _fromFault(fault, ctx);
      // Without a parse context the output was never read: not the plugin's
      // fault, so nothing is reported.
      return out == null ? view : view.withRejectedReason(reason);
  }
}

ChatOutcomeView _badRequest() => const ChatOutcomeView(
  end: ChatMessageEnd.error,
  card: ChatCardKind.badRequest,
  errorCode: AiErrorCode.badRequest,
);

ChatOutcomeView _rateLimited(ChatOutcomeContext ctx, Duration? wait) {
  final byWait = ctx.now.add(wait ?? chatDefaultRateWait);
  final paused = ctx.pausedUntil;
  return ChatOutcomeView(
    end: ChatMessageEnd.error,
    card: ChatCardKind.rateLimited,
    errorCode: AiErrorCode.rateLimit,
    retryAt: paused != null && paused.isAfter(byWait) ? paused : byWait,
  );
}

/// The card of a fault that has a fetch (or a rate limit) behind it. Faults
/// without one are the run's own: a timeout, or a plugin that broke a limit.
ChatOutcomeView _fromFault(RunFault fault, ChatOutcomeContext ctx) =>
    switch (fault.kind) {
      RunFaultKind.rateLimited => _rateLimited(ctx, fault.retryAfter),
      RunFaultKind.network => ChatOutcomeView(
        end: ChatMessageEnd.error,
        card: ChatCardKind.network,
        errorCode: AiErrorCode.server,
        host: ctx.host,
      ),
      RunFaultKind.timeout => const ChatOutcomeView(
        end: ChatMessageEnd.stopped,
        card: ChatCardKind.timeout,
        errorCode: AiErrorCode.server,
      ),
      RunFaultKind.blockedHost || RunFaultKind.notConsented => ChatOutcomeView(
        end: ChatMessageEnd.error,
        card: ChatCardKind.hostNotAllowed,
        errorCode: AiErrorCode.server,
        host: ctx.host,
      ),
      RunFaultKind.invalidRequest =>
        (fault.fetch?.message.contains(_bodyRefusedMarker) ?? false)
            ? const ChatOutcomeView(
                end: ChatMessageEnd.error,
                card: ChatCardKind.tooLarge,
                errorCode: AiErrorCode.tooLarge,
              )
            : _badRequest(),
      // A bad answer of the service is a bad request; a plugin that broke a
      // limit (memory, stack, output size) is a plugin error.
      RunFaultKind.invalidOutput =>
        fault.fetch != null ? _badRequest() : _pluginError(),
      // A refused certificate is the connection's fault, not the plugin's.
      RunFaultKind.server when fault.insecure => ChatOutcomeView(
        end: ChatMessageEnd.error,
        card: ChatCardKind.network,
        errorCode: AiErrorCode.server,
        host: ctx.host,
      ),
      // Otherwise a run or a fetch never ends in these; a script's own error
      // codes are read from its message instead.
      RunFaultKind.quota ||
      RunFaultKind.server ||
      RunFaultKind.auth ||
      RunFaultKind.gone ||
      RunFaultKind.unsupported ||
      RunFaultKind.restricted ||
      RunFaultKind.live => _pluginError(),
      // The runtime or the app failed (`RunFailed(internal)`).
      RunFaultKind.internal => _pluginError(),
    };

ChatOutcomeView _pluginError() => const ChatOutcomeView(
  end: ChatMessageEnd.error,
  card: ChatCardKind.pluginError,
  errorCode: AiErrorCode.server,
);

ChatOutcomeView _fromScriptError(RunScriptError e, ChatOutcomeContext ctx) {
  final code = AiErrorCode.parse(e.message);
  // A plain server failure with a failing fetch behind it is that fetch
  // failure; every other code says more than the fetch does.
  final fetch = e.fetchFailure;
  if (code == AiErrorCode.server && fetch != null) {
    return _fromFault(fetchFault(fetch), ctx);
  }
  ChatOutcomeView card(ChatCardKind kind) =>
      ChatOutcomeView(end: ChatMessageEnd.error, card: kind, errorCode: code);
  return switch (code) {
    AiErrorCode.key => card(ChatCardKind.badKey),
    AiErrorCode.quota => card(ChatCardKind.quota),
    AiErrorCode.rateLimit => _rateLimited(ctx, e.retryAfter),
    AiErrorCode.config => card(ChatCardKind.config),
    AiErrorCode.badRequest => card(ChatCardKind.badRequest),
    AiErrorCode.modelNotFound => card(ChatCardKind.modelNotFound),
    AiErrorCode.contextLength => card(ChatCardKind.contextLength),
    AiErrorCode.tooLarge => card(ChatCardKind.tooLarge),
    AiErrorCode.blocked => card(ChatCardKind.blocked),
    AiErrorCode.empty => card(ChatCardKind.empty),
    AiErrorCode.server => card(ChatCardKind.server),
  };
}

ChatOutcomeView _fromFailed(RunFailed f, ChatOutcomeContext ctx) {
  // A fetch behind the failure shows its own card, whatever the reason; a
  // timeout ends the message as stopped either way.
  final v = _fromFault(classifyFault(f, fetchWinsOnFailed: true)!, ctx);
  if (f.reason != RunFailReason.timeout || v.end == ChatMessageEnd.stopped) {
    return v;
  }
  return ChatOutcomeView(
    end: ChatMessageEnd.stopped,
    card: v.card,
    errorCode: v.errorCode,
    host: v.host,
    retryAt: v.retryAt,
  );
}
