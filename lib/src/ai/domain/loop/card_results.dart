import '../conversation/ai_message.dart';
import '../conversation/parts.dart';
import '../output/ai_error_code.dart';
import '../output/chat_outcome.dart';
import '../output/chat_output_parser.dart';

/// The card of a turn that failed for a reason inside the app (a flight that
/// threw, a round that could not be written).
const internalErrorView = ChatOutcomeView(
  end: ChatMessageEnd.error,
  card: ChatCardKind.server,
  action: ChatCardAction.retry,
  errorCode: AiErrorCode.server,
);

/// Default timeout for one tool run in `LoopDriver` (longer than
/// `sourcePortDeadline` so source tools can return their own 25 s outcome).
const Duration defaultToolTimeout = Duration(seconds: 30);

/// What the model reads for a call that did not run.
const stoppedByUserText = 'not run: stopped by the user';
const newMessageText = 'not run: the user sent a new message instead';
const deniedByUserText = 'not run: the user declined this action';
const expiredText = 'not run: the request expired';
const tooLargeSkippedText = 'not run: the conversation grew too large to go on';
const limitSkippedText = 'not run: the limit for this turn was reached';
const toolTimedOutText = 'the tool took too long and was stopped';
const writeTimedOutText =
    'the tool took too long; it is not known whether it changed anything';
const writeTimedOutBeforeChangeText = 'not run: timed out before the change';
const writeStoppedBeforeChangeText = 'not run: stopped before the change';
const writeStillRunningText =
    'not run: an earlier action timed out and may still be running';
const interruptedSkippedText =
    'not run: an earlier action of this turn was interrupted';

/// The card of a turn that hit the item limit.
const limitReachedView = ChatOutcomeView(
  end: ChatMessageEnd.error,
  card: ChatCardKind.limitReached,
);

/// The card of a turn that grew too large to go on.
const tooLargeView = ChatOutcomeView(
  end: ChatMessageEnd.error,
  card: ChatCardKind.tooLarge,
  action: ChatCardAction.newConversation,
  errorCode: AiErrorCode.tooLarge,
);

/// The stored error code of a turn that hit the item or call limit.
const limitReachedCode = 'limit_reached';

/// Stored on a write row that settled during grace after a timeout (done or
/// plain error) so a retry after a failed sibling skip still knows the round
/// halted.
const batchHaltedCode = 'batch_halted';

/// Stored on a row that finished after a Stop (done, error, or read timeout),
/// or on a ToolBatch stop-skipped row, so a retry after a failed sibling skip
/// still knows the round was stopped.
const batchStoppedCode = 'batch_stopped';

/// Whether [m] is a tool row that ended its turn by hitting the item limit.
bool isLimitToolRow(AiMessage m) =>
    m.role == AiMessageRole.tool &&
    m.parts.any((p) => p is ErrorPart && p.code == limitReachedCode);

/// Whether [m] is an assistant row that ended its turn because the round or
/// turn grew too large (`error(too_large)`).
bool isTooLargeRow(AiMessage m) =>
    m.role == AiMessageRole.assistant &&
    m.state == AiMessageState.error &&
    m.parts.any((p) => p is ErrorPart && p.code == AiErrorCode.tooLarge.wire);

/// Plain text of the [ToolResultPart] on [card], or null when it has none.
String? resultTextOf(AiMessage card) {
  for (final p in card.parts) {
    if (p is ToolResultPart) {
      return p.content.whereType<TextPart>().map((t) => t.text).join();
    }
  }
  return null;
}

/// Whether [card] is a persisted interruption barrier: an `unknown` or `error`
/// tool row with no recorded result text, or a tool row already skipped as
/// `interrupted`.
bool isInterruptedBarrier(AiMessage card) =>
    card.role == AiMessageRole.tool &&
    (((card.state == AiMessageState.unknown ||
                card.state == AiMessageState.error) &&
            resultTextOf(card) == null) ||
        (card.state == AiMessageState.skipped &&
            (confirmOf(card)?.reason == 'interrupted' ||
                resultTextOf(card) == interruptedSkippedText)));

/// When a round already ended by item limit, write timeout, user stop or
/// oversize blob (for instance after a sibling skip threw and left a later
/// row `allowed`), returns the skip wording those open rows must receive
/// instead of running. Null for a normal round.
({String text, String? reason})? haltedRoundSkip(List<AiMessage> cards) {
  for (final c in cards) {
    if (isLimitToolRow(c) || resultTextOf(c) == limitSkippedText) {
      return (text: limitSkippedText, reason: null);
    }
  }
  for (final c in cards) {
    if (isInterruptedBarrier(c)) {
      return (text: interruptedSkippedText, reason: 'interrupted');
    }
  }
  for (final c in cards) {
    final text = resultTextOf(c);
    if (text == writeTimedOutText ||
        text == writeTimedOutBeforeChangeText ||
        text == writeStillRunningText ||
        c.parts.any((p) => p is ErrorPart && p.code == batchHaltedCode)) {
      return (text: writeStillRunningText, reason: null);
    }
  }
  for (final c in cards) {
    final text = resultTextOf(c);
    // Match only a ToolBatch stop (`writeStoppedBeforeChangeText`,
    // `confirm.reason == 'stopped'`, or `batchStoppedCode`), not a bare
    // `stoppedByUserText` from a switch's `skipOpen(onlyAllowed: true)`,
    // which leaves pending cards open for the user to allow afterwards.
    if (text == writeStoppedBeforeChangeText ||
        confirmOf(c)?.reason == 'stopped' ||
        c.parts.any((p) => p is ErrorPart && p.code == batchStoppedCode)) {
      return (text: stoppedByUserText, reason: 'stopped');
    }
  }
  for (final c in cards) {
    if (resultTextOf(c) == tooLargeSkippedText ||
        confirmOf(c)?.reason == AiErrorCode.tooLarge.wire) {
      return (text: tooLargeSkippedText, reason: AiErrorCode.tooLarge.wire);
    }
  }
  return null;
}

ToolCallPart? callOf(AiMessage card) {
  for (final p in card.parts) {
    if (p is ToolCallPart) return p;
  }
  return null;
}

ConfirmPart? confirmOf(AiMessage card) {
  for (final p in card.parts) {
    if (p is ConfirmPart) return p;
  }
  return null;
}

ToolResultPart errorResult(ToolCallPart call, String text) => ToolResultPart(
  id: call.id,
  providerId: call.providerId,
  name: call.name,
  isError: true,
  content: [TextPart(text)],
);

/// The parts of a card that did not run: the call, its confirm part (when it
/// had one) with the new [status] and [reason], the result text, and an
/// explicit empty [SentPart] when [isSource] is true.
List<AiPart> skippedParts(
  AiMessage card,
  ToolCallPart call,
  String text, {
  ConfirmStatus status = ConfirmStatus.denied,
  String? reason,
  bool isSource = false,
}) {
  final confirm = confirmOf(card);
  return [
    call,
    if (confirm != null)
      ConfirmPart(
        callId: call.id,
        status: status,
        reason: reason,
        askReason: confirm.askReason,
      ),
    errorResult(call, text),
    if (isSource) SentPart(callId: call.id, state: SentState.nothing),
  ];
}

/// Returns an immutable deep copy of [sent] as a [SentPart] with [callId] and
/// [state], detaching every mutable collection (`hosts`, `runs`, nested
/// `fields`, `handles`).
SentPart snapshotSentPart(SentPart sent, {String? callId, SentState? state}) =>
    SentPart(
      callId: callId ?? sent.callId,
      state: state ?? sent.state,
      installId: sent.installId,
      source: sent.source,
      hosts: List<String>.unmodifiable(sent.hosts),
      hostsMore: sent.hostsMore,
      runs: List<SentRun>.unmodifiable([
        for (final r in sent.runs)
          SentRun(
            script: r.script,
            fields: List<SentField>.unmodifiable([
              for (final f in r.fields)
                SentField(label: f.label, value: f.value),
            ]),
          ),
      ]),
      handles: Map<String, SentHandle>.unmodifiable({
        for (final e in sent.handles.entries)
          e.key: SentHandle(
            kind: e.value.kind,
            value: e.value.value,
            title: e.value.title,
          ),
      }),
      rateLimited: sent.rateLimited,
    );

/// Whether [runs] begins with every run of [prefix] in exact order.
bool sentRunsStartWith(List<SentRun> runs, List<SentRun> prefix) {
  if (runs.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (runs[i] != prefix[i]) return false;
  }
  return true;
}

/// Whether [incoming] is a valid start record: it must carry a resolved
/// non-empty `installId` and a non-empty `runs` list.
bool isValidStartSent(SentPart incoming) =>
    (incoming.installId?.trim().isNotEmpty ?? false) &&
    incoming.runs.isNotEmpty;

/// Whether [incoming] is a valid next start record after [prior]: both must
/// carry the exact same non-empty `installId`, and [incoming.runs] must
/// strictly extend [prior.runs] as an ordered prefix (preserving duplicate
/// runs).
bool canExtendStartSent(SentPart prior, SentPart incoming) {
  if (!isValidStartSent(prior) || !isValidStartSent(incoming)) return false;
  if (incoming.installId != prior.installId) return false;
  return incoming.runs.length > prior.runs.length &&
      sentRunsStartWith(incoming.runs, prior.runs);
}

/// Merges a later [SentPart] with an earlier committed [SentPart] for the same
/// call so finalization or a later start update never moves usage to another
/// install, erases an earlier committed start, drops or rewrites prior runs,
/// or loses a rate-limit flag. When [capRunsAtPrior] is true (after a refused
/// start with no later accepted start), `runs` stays capped at [prior.runs]
/// while keeping completion metadata and rate-limit flags for accepted runs.
SentPart mergeSentParts(
  SentPart prior,
  SentPart next, {
  bool capRunsAtPrior = false,
}) {
  if (prior.installId != null &&
      next.installId != null &&
      next.installId != prior.installId) {
    return snapshotSentPart(prior);
  }
  final state = next.state == SentState.nothing ? prior.state : next.state;
  final runs = !capRunsAtPrior && sentRunsStartWith(next.runs, prior.runs)
      ? next.runs
      : prior.runs;
  final hosts = [
    ...prior.hosts,
    for (final h in next.hosts)
      if (!prior.hosts.contains(h)) h,
  ];
  final handles = prior.handles.isEmpty
      ? next.handles
      : next.handles.isEmpty
      ? prior.handles
      : {...prior.handles, ...next.handles};
  return snapshotSentPart(
    SentPart(
      callId: next.callId,
      state: state,
      installId: prior.installId ?? next.installId,
      source: prior.source ?? next.source,
      hosts: hosts,
      hostsMore: prior.hostsMore || next.hostsMore,
      runs: runs,
      handles: handles,
      rateLimited: prior.rateLimited || next.rateLimited,
    ),
  );
}

/// The parts of a finished call: call, its confirm part, the result and, when
/// present, what a write changed ([done]) or what a source call sent ([sent]).
List<AiPart> finishedParts(
  AiMessage card,
  ToolCallPart call,
  ToolResultPart result, {
  DonePart? done,
  SentPart? sent,
}) {
  final confirm = confirmOf(card);
  return [call, ?confirm, result, ?done, ?sent];
}

/// Snake-case form of a card name, for stored codes (`pluginUpdated` ->
/// `plugin_updated`).
String snakeCase(String camel) =>
    camel.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');

/// The error the model gets for a call the app refuses before it runs.
String refusalText(ChatCallRefusal refusal) => 'not run: ${refusal.modelText}';
