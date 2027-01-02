/// The web search a tool may use, as a port with no Flutter and no Riverpod.
library;

import 'ai_tool.dart';
import 'item_caps.dart';

/// The name of the tool that searches the web.
const String webSearchToolName = 'web_search';

/// The result of a search over the turn's cap.
const String webSearchLimitText =
    'web search limit ($maxWebRunsPerTurn) reached; answer with what you have';

/// What the model reads for a search that gave no answer. Fixed texts, so the
/// app can tell them apart in a stored chat and no plugin words get through.
String webSearchErrorText(
  WebSearchFailure kind, {
  Duration? retryAfter,
}) => switch (kind) {
  WebSearchFailure.noPlugin => 'no web search plugin is installed',
  WebSearchFailure.needsChoice => 'no web search plugin is chosen',
  WebSearchFailure.needsSetup => 'web search needs setup',
  WebSearchFailure.auth => 'web search key was refused; do not retry this turn',
  WebSearchFailure.quota =>
    'web search quota is used up; do not retry this turn',
  WebSearchFailure.rateLimited =>
    'web search is rate-limited, '
        '${retryAfter == null ? '' : 'retry after ${retryAfter.inSeconds} s; '}'
        'do not retry this turn',
  WebSearchFailure.network => 'web search network unavailable',
  WebSearchFailure.timeout => 'web search timed out',
  WebSearchFailure.server => 'web search server error',
  WebSearchFailure.badAnswer => 'web search returned invalid output',
  WebSearchFailure.busy => 'web search is busy',
  WebSearchFailure.pluginChanged => 'web search plugin changed',
  WebSearchFailure.cancelled => 'cancelled',
  WebSearchFailure.notRecorded => 'web search did not run',
};

/// One page a web search found.
class WebResult {
  const WebResult({
    required this.title,
    required this.url,
    required this.snippet,
    this.date,
  });

  final String title;

  /// An `https` or `http` address without user info.
  final String url;

  /// May be empty.
  final String snippet;

  /// `YYYY-MM-DD`, when the service gave a real one.
  final String? date;

  @override
  bool operator ==(Object other) =>
      other is WebResult &&
      other.title == title &&
      other.url == url &&
      other.snippet == snippet &&
      other.date == date;

  @override
  int get hashCode => Object.hash(title, url, snippet, date);

  @override
  String toString() => 'WebResult($url)';
}

/// Why a search gave no answer. Never carries the plugin's own message: it may
/// hold the key.
enum WebSearchFailure {
  /// No web plugin is installed.
  noPlugin,

  /// Several are installed and none is chosen.
  needsChoice,

  /// A required setting is empty.
  needsSetup,
  auth,
  quota,
  network,
  timeout,
  rateLimited,
  busy,
  pluginChanged,

  /// The answer could not be read.
  badAnswer,

  /// The user stopped the turn.
  cancelled,

  /// What would be sent could not be recorded, so nothing ran.
  notRecorded,
  server,
}

/// Per-call runtime hooks of [WebSearchPort.search].
class WebSearchCtx {
  const WebSearchCtx({
    required this.cancelled,
    required this.recordSent,
    required this.deadlineAt,
  });

  final bool Function() cancelled;

  /// As `ToolEnv.recordSent`: the plugin runs only after it returned true.
  final Future<bool> Function(ToolSent sent) recordSent;

  /// When the whole tool call must have ended.
  final DateTime deadlineAt;
}

sealed class WebSearchAnswer {
  const WebSearchAnswer(this.sent);

  /// What was sent, or [ToolSent.nothing]. [ToolSent.source] is the name of
  /// the search service.
  final ToolSent sent;
}

/// The service answered; [results] is empty when it found nothing.
final class WebSearchFound extends WebSearchAnswer {
  const WebSearchFound({required this.results, required ToolSent sent})
    : super(sent);

  final List<WebResult> results;
}

final class WebSearchFailed extends WebSearchAnswer {
  const WebSearchFailed({
    required this.kind,
    required ToolSent sent,
    this.retryAfter,
  }) : super(sent);

  final WebSearchFailure kind;

  /// The wait asked for, only with [WebSearchFailure.rateLimited].
  final Duration? retryAfter;
}

abstract interface class WebSearchPort {
  /// Searches the web for [query] (1-200 characters once trimmed) with the
  /// plugin in use at this moment.
  Future<WebSearchAnswer> search(String query, WebSearchCtx ctx);
}

/// The port of a build that searches nothing.
class NoWebSearch implements WebSearchPort {
  const NoWebSearch();

  @override
  Future<WebSearchAnswer> search(String query, WebSearchCtx ctx) async =>
      const WebSearchFailed(
        kind: WebSearchFailure.noPlugin,
        sent: ToolSent.nothing(),
      );
}
