import 'dart:convert';

import '../conversation/parts.dart';
import '../settings/tool_groups.dart';
import 'ai_tool.dart';
import 'ai_tool_registry.dart';
import 'item_caps.dart';
import 'source_budget.dart';
import 'source_port.dart';
import 'source_refs.dart';
import 'tool_args.dart';
import 'tool_env.dart';
import 'tool_rows.dart';

export 'source_budget.dart';

part 'browse_source_tool.dart';
part 'source_tool_outcome.dart';

/// The three online music-source read tools.
final AiToolProvider sourceToolProvider = BuiltinToolProvider(const [
  ListSourcesTool(),
  SearchSourceTool(),
  BrowseSourceTool(),
]);

class ListSourcesTool extends AiTool {
  const ListSourcesTool();

  @override
  String get name => 'list_sources';

  @override
  String get description =>
      'Lists installed online music sources with their state and supported '
      'pages (no network). `items` rows are "sourceId|name|state|pages" '
      '(state is ready, locked, paused, needsSetup, or broken; paused includes '
      'retry seconds). `current` is the default sourceId when available.';

  @override
  AiToolGroup get group => AiToolGroup.onlineSources;

  @override
  Map<String, Object?> get parameters => objectSchema(const {});

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env) async {
    final List<SourceInfo> list;
    try {
      list = await env.sources.sources();
    } on SourcePortUnavailable catch (e) {
      return ToolOutcome.error(e.message, sent: const ToolSent.nothing());
    }
    String? currentId;
    final rows = <String>[];
    for (final s in list) {
      if (s.current) currentId = s.id;
      final stateText = switch (s.state) {
        SourceState.paused
            when s.retryAfter != null && s.retryAfter!.inSeconds > 0 =>
          'paused (${s.retryAfter!.inSeconds}s)',
        _ => s.state.name,
      };
      rows.add(joinRow([s.id, s.name, stateText, s.pages.join(',')]));
    }
    final kept = maxFittingSourcePrefix(
      rows.length,
      (n) =>
          sourceUtf8JsonBytes({
            if (currentId != null) 'current': sanitizeSourceHeadText(currentId),
            'items': rows.sublist(0, n),
            'format': 'sourceId|name|state|pages',
          }) <=
          toolResultMaxBytes,
    );
    return ToolOutcome.ok(
      jsonEncode({
        if (currentId != null) 'current': sanitizeSourceHeadText(currentId),
        'items': rows.sublist(0, kept),
        'format': 'sourceId|name|state|pages',
      }),
      sent: const ToolSent.nothing(),
    );
  }
}

class SearchSourceTool extends AiTool {
  const SearchSourceTool();

  @override
  String get name => 'search_source';

  @override
  String get description =>
      'Searches one installed online music source. Sends `query` to the '
      'source host. Song rows in `items` are '
      '"trackId|title|artist|album|durationSec|plays" where `trackId` is a '
      'Hilody song id usable with play_tracks, queue_tracks, and playlist '
      'tools, and `plays` is the play count reported by the source, empty when '
      'unknown. '
      '`collections` rows are "ref|kind|title|artist" where `ref` is an '
      'app-issued handle to pass to browse_source. `cut` counts cards dropped '
      'past `limit`; copy `next` to fetch the next page.';

  @override
  AiToolGroup get group => AiToolGroup.onlineSources;

  @override
  Map<String, Object?> get parameters => objectSchema(
    {
      'query': {
        'type': 'string',
        'description': 'Search query (1-200 characters).',
      },
      'source': {
        'type': 'string',
        'description':
            'Optional sourceId or unique source name from list_sources. '
            'Defaults to the current source.',
      },
      'limit': limitProperty(
        sourcePageMax,
        description: 'Max total rows (songs + collections), 1-50, default 20.',
      ),
      'next': {
        'type': 'string',
        'description':
            'Optional next-page handle copied from a previous result.',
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
    final limit = args.intOr('limit', sourcePageDefault);
    final sourceArg = args.string('source');
    final nextHandle = args.string('next');

    final List<SourceInfo> list;
    try {
      list = await env.sources.sources();
    } on SourcePortUnavailable catch (e) {
      return ToolOutcome.error(e.message, sent: const ToolSent.nothing());
    }

    final resolution = resolveSourceInfo(
      list,
      sourceArg == null
          ? const SourceTarget.current()
          : SourceTarget.named(sourceArg),
    );
    if (resolution is SourceNotResolved) {
      return ToolOutcome.error(resolution.reason, sent: resolution.refusalSent);
    }
    final info = (resolution as SourceResolved).info;

    if (!info.pages.contains('search')) {
      return ToolOutcome.error(
        'page search is not supported by ${sanitizeSourceHeadText(info.name)}',
        sent: ToolSent.nothing(installId: info.id, source: info.name),
      );
    }

    final usage = await env.turnUsage();
    final capError = _checkTurnCap(usage, info);
    if (capError != null) return capError;

    final nextOrigin = SourceNextOrigin(page: 'search', target: query);
    String? nextToken;
    if (nextHandle != null) {
      final refs = await env.sourceRefs();
      nextToken = resolveSourceNextHandle(
        refs,
        installId: info.id,
        handle: nextHandle,
        expectedOrigin: nextOrigin,
      );
      if (nextToken == null) {
        return ToolOutcome.error(
          refNotFromResultText,
          sent: ToolSent.nothing(installId: info.id, source: info.name),
        );
      }
    }

    if (!deadlineAt.isAfter(env.now())) {
      return ToolOutcome.error(
        sourceFailureText(SourceFailureKind.timeout),
        sent: ToolSent.nothing(installId: info.id, source: info.name),
      );
    }

    final answer = await env.sources.search(
      SourceTarget.install(info.id),
      query,
      nextToken: nextToken,
      limit: limit,
      ctx: SourceCallCtx(
        cancelled: env.cancelled,
        recordSent: env.recordSent,
        pickRows: pickSourceRows,
        usage: usage,
        deadlineAt: deadlineAt,
      ),
    );
    return _answerToOutcome(
      answer,
      limit: limit,
      rowId: env.callRowId,
      nextOrigin: nextOrigin,
    );
  }
}
