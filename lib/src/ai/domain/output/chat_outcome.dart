import 'ai_error_code.dart';
import 'chat_output_parser.dart';

/// Where the assistant message ends up after a run.
enum ChatMessageEnd {
  /// The reply is complete; its final text replaces the streamed text.
  complete,

  /// The run failed; streamed text is kept.
  error,

  /// The run was stopped (by the user, a timeout, a plugin change, a closed
  /// app); streamed text is kept.
  stopped,

  /// Nothing was sent: the chat could not start.
  blocked,
}

/// The card a chat shows under a message. The chat UI turns it into text;
/// nothing here is a UI string.
enum ChatCardKind {
  /// The plugin is paused or the provider limited the rate; see `retryAt`.
  rateLimited,
  previousTurnBusy,
  previousTurnStuck,
  needsConfig,
  pluginRemoved,
  pluginBroken,
  pluginUpdated,
  stopped,
  timeout,
  pluginError,
  interrupted,
  network,
  hostNotAllowed,
  badKey,
  quota,
  config,
  badRequest,
  modelNotFound,
  contextLength,
  tooLarge,
  blocked,
  empty,
  server,

  /// The reply asked for more changes than one turn may make.
  limitReached;

  /// The button of this card, live or reloaded.
  ChatCardAction get action => switch (this) {
    rateLimited ||
    previousTurnBusy ||
    previousTurnStuck ||
    pluginUpdated ||
    timeout ||
    pluginError ||
    interrupted ||
    network ||
    badRequest ||
    quota ||
    blocked ||
    empty ||
    server => ChatCardAction.retry,
    needsConfig || badKey || config => ChatCardAction.openPluginSettings,
    pluginBroken => ChatCardAction.openPlugin,
    pluginRemoved => ChatCardAction.choosePlugin,
    modelNotFound => ChatCardAction.changeModel,
    contextLength || tooLarge => ChatCardAction.newConversation,
    stopped || hostNotAllowed || limitReached => ChatCardAction.none,
  };
}

/// The one button a card offers (none = no button).
enum ChatCardAction {
  none,
  retry,
  openPluginSettings,
  openPlugin,
  choosePlugin,
  newConversation,
  changeModel,
}

/// The pure result of mapping a run outcome: what the message becomes, which
/// card to show and its parameters.
class ChatOutcomeView {
  const ChatOutcomeView({
    required this.end,
    this.card,
    this.errorCode,
    this.host,
    this.retryAt,
    this.titles = const [],
    this.keepStreamedText = true,
    this.output,
    this.limit,
    this.rejectedReason,
  });

  /// A reply that passed the parser.
  const ChatOutcomeView.complete(ChatRoundOutput this.output)
    : end = ChatMessageEnd.complete,
      card = null,
      errorCode = null,
      host = null,
      retryAt = null,
      titles = const [],
      keepStreamedText = false,
      limit = null,
      rejectedReason = null;

  /// The app closed during the turn (the chat found the message still
  /// streaming after a restart). Retry acts on the latest turn only.
  const ChatOutcomeView.interrupted()
    : end = ChatMessageEnd.stopped,
      card = ChatCardKind.interrupted,
      errorCode = AiErrorCode.server,
      host = null,
      retryAt = null,
      titles = const [],
      keepStreamedText = true,
      output = null,
      limit = null,
      rejectedReason = null;

  final ChatMessageEnd end;
  final ChatCardKind? card;
  ChatCardAction get action => card?.action ?? ChatCardAction.none;

  /// The contract code to store with the error (code and kind only); null
  /// when nothing is stored as an error.
  final AiErrorCode? errorCode;

  /// The host a network or permission card names, when known.
  final String? host;

  /// When a retry is allowed (rate limit, plugin pause).
  final DateTime? retryAt;

  /// Titles of the settings a plugin still needs.
  final List<String> titles;

  /// False only when the final text replaces the streamed text.
  final bool keepStreamedText;

  /// The valid reply, only for [ChatMessageEnd.complete].
  final ChatRoundOutput? output;

  /// Set with [ChatCardKind.limitReached].
  final ChatLimitExceeded? limit;

  /// Why the parser refused the plugin's output (a fixed developer string,
  /// never plugin text); set only when the output was read and refused, so
  /// the run log can say so.
  final String? rejectedReason;

  /// This view with [rejectedReason] set.
  ChatOutcomeView withRejectedReason(String reason) => ChatOutcomeView(
    end: end,
    card: card,
    errorCode: errorCode,
    host: host,
    retryAt: retryAt,
    titles: titles,
    keepStreamedText: keepStreamedText,
    output: output,
    limit: limit,
    rejectedReason: reason,
  );

  bool get isError => end == ChatMessageEnd.error;
}
