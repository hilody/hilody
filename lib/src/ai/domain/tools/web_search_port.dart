/// The web search a tool may use, as a port with no Flutter and no Riverpod.
library;

import 'ai_tool.dart';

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
