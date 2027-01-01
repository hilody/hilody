import 'dart:async';

import 'package:logging/logging.dart';

import '../../domain/logs/failure_log_line.dart';
import '../../domain/logs/log_redaction.dart';
import '../../domain/logs/run_log_event.dart';
import '../../domain/logs/run_log_limits.dart';
import '../../domain/run/plugin_engine.dart';
import '../../domain/run/run_outcome.dart';
import '../../domain/run/run_request.dart';
import '../logs/plugin_run_log.dart';
import '../store/plugin_config_store.dart';
import '../store/plugin_rows.dart';
import '../store/plugin_storage_store.dart';
import 'fetch_handler.dart';
import 'run_setup.dart';

final _applog = Logger('plugin_run');

/// Turns the end of a run into a run log event: picks what is worth writing,
/// builds the event, redacts it and hands it to the [PluginRunLog] without
/// waiting. A failed run also gets one INFO line in the app log.
class RunLogRecorder {
  RunLogRecorder({
    required this._log,
    required this._rows,
    required this._config,
    required this._storage,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final PluginRunLog _log;
  final PluginRows _rows;
  final PluginConfigStore _config;
  final PluginStorageStore _storage;
  final DateTime Function() _clock;

  /// Notes a run that ended with [outcome] (the engine's [result] when it
  /// answered), hidden by [redactor] (see [redactorFor]; null: nothing is
  /// written). Written: a failed run, and a run that only printed to the
  /// console. Never throws.
  void recordRun({
    required PluginRunRequest request,
    required PreparedRun prepared,
    required JobContext context,
    required RunOutcome outcome,
    required LogRedactor? redactor,
    EngineResult? result,
  }) {
    try {
      // A streaming (chat) run writes status and error kind only: its console,
      // stack and message text may carry the conversation.
      final streaming = request.stream != null;
      final console = streaming || !request.logText
          ? const <String>[]
          : result?.logs ?? const <String>[];
      var kind = _kindOf(outcome, hasConsole: console.isNotEmpty);
      if (kind == null) return;
      // The script could only say `network`: the log names the real cause.
      if (kind == RunErrorKind.network.name &&
          _fetchFailureOf(outcome)?.kind == FetchFailureKind.tls) {
        kind = 'tls';
      }
      if (redactor == null) {
        _applog.warning('A plugin run was not logged: no redactor');
        return;
      }
      final jsError = result?.jsError;
      final event = RunLogEvent(
        time: _clock(),
        installId: request.installId,
        pluginName: prepared.pluginName,
        version: prepared.pluginVersion,
        script: request.script,
        query: request.logInput && request.logText && !streaming
            ? request.input
            : null,
        kind: kind,
        message: !request.logText
            ? null
            : streaming
            ? _codePrefix(_firstText([result?.errorMessage, jsError?.message]))
            : _firstText([
                result?.errorMessage,
                jsError?.message,
                _fetchFailureOf(outcome)?.message,
              ]),
        stack: streaming || !request.logText
            ? null
            : _firstText([jsError?.stack]),
        console: console,
        requests: request.logText
            ? context.requests
            : [
                for (final r in context.requests)
                  _withoutText(r, overflow: context.maskOverflow),
              ],
      );
      _log.append(
        capRunLogEvent(
          redactor.apply(
            context.maskOverflow ? _withoutFreeText(event) : event,
          ),
        ),
      );
      if (kind == runLogKindOk) return;
      final blocked =
          request.logText &&
              _fetchFailureOf(outcome)?.kind == FetchFailureKind.blockedHost
          ? context.requests.where((r) => r.blocked).firstOrNull?.host
          : null;
      _applog.info(
        failureLogLine(
          pluginName: prepared.pluginName,
          installId: request.installId,
          script: request.script,
          kind: kind,
          // On overflow the redactor is incomplete: print no script-chosen text.
          blockedHost: blocked == null
              ? null
              : (context.maskOverflow ? '…' : redactor.host(blocked)),
        ),
      );
    } on Object catch (error) {
      _applog.warning('A plugin run was not logged: ${error.runtimeType}');
    }
  }

  /// [event] with message, stack, console, request hosts and paths replaced by
  /// `…` (kind, script and counts stay): used when the run's secrets did not all
  /// fit in the mask set, so free text cannot be masked reliably.
  RunLogEvent _withoutFreeText(RunLogEvent event) => RunLogEvent(
    time: event.time,
    installId: event.installId,
    pluginName: event.pluginName,
    version: event.version,
    script: event.script,
    query: event.query,
    kind: event.kind,
    message: event.message == null ? null : '…',
    stack: event.stack == null ? null : '…',
    console: [for (final _ in event.console) '…'],
    requests: [
      for (final r in event.requests)
        r.copyWith(host: r.host.isEmpty ? '' : '…', path: '…'),
    ],
  );

  /// What is left of a request of a run whose text is not logged.
  RunLogRequest _withoutText(RunLogRequest r, {required bool overflow}) =>
      RunLogRequest(
        method: '',
        host: overflow ? '' : r.host,
        path: '',
        status: r.status,
        ms: r.ms,
        blocked: r.blocked,
      );

  /// Notes that a caller refused the output of a run of [script]: one
  /// failure event with the caller's fixed [reason] (never the output) and
  /// [kind]. Never throws; does nothing for a plugin that is not live.
  Future<void> recordRejected(
    String installId,
    String script,
    String reason, {
    String kind = runLogKindInvalidResponse,
  }) async {
    try {
      // Before the first await: a remove that lands meanwhile drops the event.
      final deletions = _log.deletionsOf(installId);
      final row = await _rows.liveById(installId);
      final manifest = row == null ? null : _rows.manifestOf(row);
      if (row == null || manifest == null) return;
      final stored = await _config.read(installId);
      final kept = await _storage.read(installId);
      final redactor = LogRedactor(
        schema: manifest.config,
        storedConfig: stored.values,
        storageJsons: [kept.json],
      );
      final event = RunLogEvent(
        time: _clock(),
        installId: installId,
        pluginName: row.name,
        version: row.version.toString(),
        script: script,
        kind: kind,
        message: reason,
      );
      _log.append(
        capRunLogEvent(redactor.apply(event)),
        deletionsAtStart: deletions,
      );
    } on Object catch (error) {
      _applog.warning('A rejected output was not logged: ${error.runtimeType}');
    }
  }
}

/// What hides the run's secrets, in its log event and in the host names it
/// reports; [storageAfter] is the storage the script left. Null when it cannot
/// be built (a saved URL that does not decode): then nothing may be shown.
LogRedactor? redactorFor({
  required PluginRunRequest request,
  required PreparedRun prepared,
  required JobContext context,
  String? storageAfter,
}) {
  try {
    return LogRedactor(
      schema: prepared.configSchema,
      storedConfig: prepared.storedConfig,
      configAppend: request.configAppend.values,
      storageJsons: [prepared.storageJson, ?storageAfter],
      headerSecrets: context.maskValues,
      hiddenInput:
          request.stream != null || (request.logInput && request.logText)
          ? null
          : request.input,
    );
  } on Object catch (error) {
    _applog.warning('A run redactor was not built: ${error.runtimeType}');
    return null;
  }
}

/// The log kind of [outcome]; null for the ones that are not written (the
/// run was cancelled, did not start, or ended well without console output).
String? _kindOf(RunOutcome outcome, {required bool hasConsole}) =>
    switch (outcome) {
      RunOk() => hasConsole ? runLogKindOk : null,
      RunScriptError(:final kind) => kind.name,
      RunFailed(:final reason) => reason.name,
      RunCancelled() ||
      RunBusy() ||
      RunPaused() ||
      RunNeedsConfig() ||
      RunUnavailable() => null,
    };

FetchFailureInfo? _fetchFailureOf(RunOutcome outcome) => switch (outcome) {
  RunOk(:final fetchFailure) => fetchFailure,
  RunScriptError(:final fetchFailure) => fetchFailure,
  RunFailed(:final fetchFailure) => fetchFailure,
  _ => null,
};

String? _firstText(List<String?> texts) =>
    texts.where((t) => t != null && t.isNotEmpty).firstOrNull;

final _errorCode = RegExp(r'^ai:[A-Za-z0-9_]+');

/// The leading `ai:<code>` of a chat error message; null when it has none.
/// The rest of the text may hold provider output and is never logged.
String? _codePrefix(String? message) =>
    message == null ? null : _errorCode.firstMatch(message)?.group(0);
