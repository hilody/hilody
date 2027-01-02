import 'dart:convert';

import '../conversation/parts.dart';
import '../input/skill_wire.dart';
import '../settings/tool_groups.dart';
import 'ai_tool.dart';
import 'ai_tool_registry.dart';
import 'item_caps.dart';
import 'source_budget.dart';
import 'source_info.dart';
import 'source_port.dart' show sourcePortDeadline;
import 'tool_args.dart';
import 'tool_env.dart';
import 'tool_rows.dart';
import 'web_search_port.dart';

/// The web search tool. It waits for a message that asks for it.
final AiToolProvider webToolProvider = BuiltinToolProvider(const [
  WebSearchTool(),
]);

class WebSearchTool extends AiTool {
  const WebSearchTool();

  @override
  String get name => webSearchToolName;

  @override
  String get description =>
      'Searches the web: sends `query` to the search service the user chose. '
      '`query` holds only what the user asked to find, never library items, '
      'lyrics or chat text. At most $maxWebRunsPerTurn searches per user '
      'message. Each of `items` has `id`, `title`, `site`, `date` (when '
      'known) and `text`; cite a result by its `id`.';

  @override
  AiToolGroup get group => AiToolGroup.webSearch;

  @override
  bool get readsOutside => true;

  @override
  bool get onlyWhenAsked => true;

  @override
  Map<String, Object?> get parameters => objectSchema(
    {
      'query': {
        'type': 'string',
        'description': 'Search query (1-200 characters).',
      },
    },
    required: const ['query'],
  );

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env) async {
    final deadlineAt = env.now().add(sourcePortDeadline);
    final query = validateSourceQuery(args.string('query')!);
    if (query == null) {
      return const ToolOutcome.error(
        'query must be 1-200 characters',
        sent: ToolSent.nothing(),
      );
    }
    final usage = await env.turnUsage();
    // Not `ToolOutcome.limit`: that ends the turn without an answer.
    if (!usage.canRunWeb) {
      return const ToolOutcome.error(
        webSearchLimitText,
        sent: ToolSent.nothing(),
      );
    }
    var limited = false;
    final answer = await env.web.search(
      query,
      WebSearchCtx(
        cancelled: env.cancelled,
        deadlineAt: deadlineAt,
        // The port picks the plugin, so this is where a plugin that was rate
        // limited earlier in the turn is known, before anything runs.
        recordSent: (sent) async {
          limited = usage.rateLimitedInstalls.contains(sent.installId);
          return !limited && await env.recordSent(sent);
        },
      ),
    );
    switch (answer) {
      case WebSearchFound(:final results, :final sent):
        return _found(results, sent, env.callRowId);
      case WebSearchFailed(:final kind, :final retryAfter, :final sent):
        final failure = limited
            ? WebSearchFailure.rateLimited
            : kind == WebSearchFailure.notRecorded && env.cancelled()
            ? WebSearchFailure.cancelled
            : kind;
        return ToolOutcome.error(
          webSearchErrorText(failure, retryAfter: retryAfter),
          sent: sent,
        );
    }
  }

  /// The model gets the site, never the address: the app holds the addresses
  /// ([WebSourcesPart]) under the ids the model cites.
  ToolOutcome _found(List<WebResult> results, ToolSent sent, int rowId) {
    final items = [
      for (final (i, r) in results.indexed)
        {
          'id': 'w$rowId.${i + 1}',
          'title': skillSafe(r.title),
          'site': skillSafe(Uri.parse(r.url).host),
          'date': ?r.date,
          'text': skillSafe(r.snippet),
        },
    ];
    Map<String, Object?> payload(int n) => {
      'items': items.sublist(0, n),
      'total': results.length,
    };
    final kept = maxFittingSourcePrefix(
      items.length,
      (n) => sourceUtf8JsonBytes(payload(n)) <= toolResultMaxBytes,
    );
    return ToolOutcome.ok(
      jsonEncode(payload(kept)),
      sent: sent,
      // Only what the model read can be cited.
      sources: kept == 0
          ? null
          : ToolWebSources(
              provider: sent.source ?? '',
              sources: [
                for (var i = 0; i < kept; i++)
                  WebSource(
                    id: items[i]['id']!,
                    title: results[i].title,
                    url: results[i].url,
                  ),
              ],
            ),
    );
  }
}
