import '../../database/tables.dart' show PluginRow;
import '../../plugins/data/run/plugin_pauses.dart';
import '../../plugins/data/run/plugin_runner.dart';
import '../../plugins/data/store/plugin_config_store.dart';
import '../../plugins/data/store/plugin_config_values.dart';
import '../../plugins/data/store/plugin_rows.dart';
import '../../plugins/domain/config/config_required.dart';
import '../../plugins/domain/package/plugin_kind.dart';
import '../../plugins/domain/run/run_fault.dart';
import '../../plugins/domain/run/run_outcome.dart';
import '../../plugins/domain/run/run_request.dart';
import '../domain/conversation/parts.dart';
import '../domain/settings/web_plugin_choice.dart';
import '../domain/tools/ai_tool.dart';
import '../domain/tools/item_caps.dart';
import '../domain/tools/source_info.dart';
import '../domain/tools/web_results.dart';
import '../domain/tools/web_search_port.dart';
import 'source_port_impl.dart' show aiSourceCancelPollInterval;
import 'tool_cancel_scope.dart';

/// How many results one search asks for.
const int webSearchLimit = 5;

/// The time limit of the script.
const Duration webSearchRunTimeout = Duration(seconds: 20);

/// [WebSearchPort] over the installed `web` plugins. The plugin is chosen at
/// every search, and its error messages go nowhere: they may hold the key.
class WebSearchPortImpl implements WebSearchPort {
  WebSearchPortImpl({
    required this.readPlugins,
    required this.readPluginRows,
    required this.readConfigStore,
    required this.readPauses,
    required this.readRunner,
    DateTime Function()? now,
    this.cancelPollInterval = aiSourceCancelPollInterval,
  }) : _now = now ?? DateTime.now;

  final Future<({List<PluginRow> installed, String? stored})> Function()
  readPlugins;
  final PluginRows Function() readPluginRows;
  final PluginConfigStore Function() readConfigStore;
  final PluginPauses Function() readPauses;
  final PluginRunner Function() readRunner;
  final DateTime Function() _now;
  final Duration cancelPollInterval;

  @override
  Future<WebSearchAnswer> search(String query, WebSearchCtx ctx) async {
    final (:installed, :stored) = await readPlugins();
    final id = resolveWebPlugin(
      stored: stored,
      installedIds: [for (final row in installed) row.installId],
    );
    if (id == null) {
      return _unsent(
        installed.isEmpty
            ? WebSearchFailure.noPlugin
            : WebSearchFailure.needsChoice,
      );
    }
    final row = installed.firstWhere((r) => r.installId == id);
    WebSearchFailed refuse(WebSearchFailure kind, {Duration? retryAfter}) =>
        _unsent(kind, row: row, retryAfter: retryAfter);

    final trimmed = validateSourceQuery(query);
    final manifest = readPluginRows().manifestOf(row);
    if (trimmed == null || manifest == null) {
      return refuse(WebSearchFailure.server);
    }
    final values = resolveRunConfig(
      manifest.config,
      await readConfigStore().read(id),
    );
    if (missingRequiredConfig(manifest.config, values).isNotEmpty) {
      return refuse(WebSearchFailure.needsSetup);
    }
    final pausedUntil = readPauses().until(id);
    if (pausedUntil != null) {
      return refuse(
        WebSearchFailure.rateLimited,
        retryAfter: _wait(pausedUntil),
      );
    }
    if (ctx.cancelled()) return refuse(WebSearchFailure.cancelled);
    if (!ctx.deadlineAt.isAfter(_now())) {
      return refuse(WebSearchFailure.timeout);
    }

    final runs = [
      SentRun(
        script: webSearchScript,
        fields: [SentField(label: 'query', value: trimmed)],
      ),
    ];
    final bool recorded;
    try {
      recorded = await ctx.recordSent(
        ToolSent(
          state: SentState.started,
          installId: id,
          source: row.name,
          runs: runs,
        ),
      );
    } on Object {
      return refuse(WebSearchFailure.notRecorded);
    }
    if (!recorded) return refuse(WebSearchFailure.notRecorded);

    return withToolCancelScope(
      cancelled: ctx.cancelled,
      deadlineAt: ctx.deadlineAt,
      now: _now,
      pollInterval: cancelPollInterval,
      body: (cancel, isTimedOut) async {
        // A stop during the write does not wait for the first poll.
        if (ctx.cancelled()) cancel.cancel();
        final runner = readRunner();
        final outcome = await runner.run(
          PluginRunRequest(
            installId: id,
            script: webSearchScript,
            input: {'query': trimmed, 'limit': webSearchLimit},
            timeout: webSearchRunTimeout,
            kinds: const {PluginKind.web},
            logInput: false,
            logText: false,
            persistStorage: false,
            webSession: false,
            expectedVersion: row.version,
            expectedInstalledAt: row.installedAt,
          ),
          cancel: cancel,
        );
        final fault = classifyFault(outcome);
        final sent = ToolSent(
          state: SentState.finished,
          installId: id,
          source: row.name,
          runs: runs,
          hosts: outcome.contactedHosts,
          hostsMore: outcome.hostsMore,
          rateLimited:
              fault?.kind == RunFaultKind.rateLimited || outcome is RunPaused,
        );
        WebSearchFailed failed(WebSearchFailure kind, [Duration? retryAfter]) =>
            WebSearchFailed(kind: kind, sent: sent, retryAfter: retryAfter);
        WebSearchFailed faulted(RunFault fault) => failed(
          _failureOf(fault.kind),
          fault.kind == RunFaultKind.rateLimited ? fault.retryAfter : null,
        );

        switch (outcome) {
          case RunOk(:final outputJson):
            final List<WebResult> results;
            try {
              results = readWebResults(outputJson, webSearchLimit);
            } on FormatException catch (e) {
              // The reader's own text, never a part of the answer.
              runner.reportRejectedOutput(id, webSearchScript, e.message);
              return failed(WebSearchFailure.badAnswer);
            }
            // Results count, even after a 429 the script got over.
            return results.isEmpty && fault != null
                ? faulted(fault)
                : WebSearchFound(results: results, sent: sent);
          case RunScriptError() || RunFailed():
            return faulted(fault!);
          case RunCancelled(reason: RunCancelReason.pluginChanged):
            return failed(WebSearchFailure.pluginChanged);
          case RunCancelled(reason: RunCancelReason.caller):
            return failed(
              isTimedOut()
                  ? WebSearchFailure.timeout
                  : ctx.cancelled()
                  ? WebSearchFailure.cancelled
                  : WebSearchFailure.server,
            );
          case RunBusy():
            return failed(WebSearchFailure.busy);
          case RunPaused(:final until):
            return failed(WebSearchFailure.rateLimited, _wait(until));
          case RunNeedsConfig():
            return failed(WebSearchFailure.needsSetup);
          case RunUnavailable(reason: RunUnavailableReason.notInstalled):
            return failed(WebSearchFailure.noPlugin);
          case RunUnavailable():
            return failed(WebSearchFailure.server);
        }
      },
    );
  }

  Duration? _wait(DateTime until) {
    final left = until.difference(_now());
    return left > Duration.zero ? left : null;
  }

  static WebSearchFailed _unsent(
    WebSearchFailure kind, {
    PluginRow? row,
    Duration? retryAfter,
  }) => WebSearchFailed(
    kind: kind,
    retryAfter: retryAfter,
    sent: ToolSent.nothing(installId: row?.installId, source: row?.name),
  );
}

WebSearchFailure _failureOf(RunFaultKind kind) => switch (kind) {
  RunFaultKind.auth => WebSearchFailure.auth,
  RunFaultKind.quota => WebSearchFailure.quota,
  RunFaultKind.network => WebSearchFailure.network,
  RunFaultKind.timeout => WebSearchFailure.timeout,
  RunFaultKind.rateLimited => WebSearchFailure.rateLimited,
  RunFaultKind.invalidOutput => WebSearchFailure.badAnswer,
  RunFaultKind.server ||
  RunFaultKind.blockedHost ||
  RunFaultKind.notConsented ||
  RunFaultKind.invalidRequest ||
  RunFaultKind.gone ||
  RunFaultKind.unsupported ||
  RunFaultKind.restricted ||
  RunFaultKind.live ||
  RunFaultKind.internal => WebSearchFailure.server,
};
