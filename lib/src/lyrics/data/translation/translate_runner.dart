import '../../../plugins/data/run/plugin_pauses.dart';
import '../../../plugins/data/run/plugin_runner.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/domain/run/run_fault.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import '../../../plugins/domain/run/run_request.dart';
import '../../domain/translation/translate_input.dart';
import '../../domain/translation/translate_output.dart';
import '../../domain/translation/translation_failure.dart';

/// What one `translate.lines` run came to, for the job that sent the chunk.
sealed class ChunkResult {
  const ChunkResult();
}

/// The answer passed the output rules; the job caches it.
final class ChunkDone extends ChunkResult {
  const ChunkDone(this.chunk);

  final TranslateChunk chunk;
}

/// The chunk failed; the job stops with [failure].
final class ChunkFailed extends ChunkResult {
  const ChunkFailed(this.failure);

  final TranslationFailure failure;
}

/// Why a chunk is sent again instead of failing.
enum RequeueReason {
  /// Every runtime slot was taken (the runner's admission should prevent it).
  busy,

  /// The plugin was switched (update, repair, remove) while the chunk ran.
  pluginChanged,

  /// The resend after a server error was dropped before it went. Only the job
  /// sets it; the runner never sends it.
  server,
}

/// Nothing usable came back and nothing is wrong: ask again.
final class ChunkRequeue extends ChunkResult {
  const ChunkRequeue(this.reason);

  final RequeueReason reason;
}

/// The caller's own cancel ended the run: no failure, nothing cached.
final class ChunkCancelled extends ChunkResult {
  const ChunkCancelled();
}

/// What differs between the scripts that answer lyrics chunk by chunk.
abstract interface class ChunkScript {
  /// The manifest script key: `translate.lines` or `romanize.lines`.
  String get name;

  /// The plugin kinds that may run it.
  Set<PluginKind> get kinds;

  Map<String, Object?> input(
    List<String> lines,
    String to, {
    SongContext? song,
    List<String>? allLines,
  });

  TranslateOutput read(String json, List<String> sent, String to);
}

/// The `translate.lines` script.
class TranslateScript implements ChunkScript {
  const TranslateScript();

  @override
  String get name => 'translate.lines';

  @override
  Set<PluginKind> get kinds => const {
    PluginKind.translate,
    PluginKind.aiTranslate,
  };

  @override
  Map<String, Object?> input(
    List<String> lines,
    String to, {
    SongContext? song,
    List<String>? allLines,
  }) => buildTranslateInput(lines, to, song: song, allLines: allLines);

  @override
  TranslateOutput read(String json, List<String> sent, String to) =>
      readTranslateOutput(json, sent, to: to);
}

/// The only code that calls the plugin runner for lyrics chunks: builds the
/// [ChunkScript]'s request and maps every [RunOutcome] to a [ChunkResult]
/// (PLUG-02 run contract C3, Translation column).
///
/// No `configAppend` is ever sent: the model, style and note are the plugin's
/// own stored settings. Nothing here logs lyric text.
class TranslateRunner {
  TranslateRunner(
    this._runner,
    this._pauses, {
    DateTime Function()? now,
    this.script = const TranslateScript(),
  }) : _now = now ?? DateTime.now;

  final ChunkScript script;

  final PluginRunner _runner;
  final PluginPauses _pauses;
  final DateTime Function() _now;

  /// Translates [lines] (already unique, trimmed) of the song into [to] with
  /// the plugin [installId]. [allLines] are every line of the song, sent as
  /// context. [timeout] is the plugin's own `timeoutSec`. [stillWanted] is
  /// asked after the wait for a runtime slot, before anything is sent. A
  /// plugin that is no longer at [version], or no longer the install of
  /// [installedAt], then is sent nothing either. Never throws.
  Future<ChunkResult> runChunk({
    required String installId,
    required List<String> lines,
    required String to,
    required Duration timeout,
    SongContext? song,
    List<String>? allLines,
    RunCancel? cancel,
    bool Function()? stillWanted,
    int? version,
    int? installedAt,
  }) async {
    final outcome = await _runner.run(
      PluginRunRequest(
        installId: installId,
        script: script.name,
        input: script.input(lines, to, song: song, allLines: allLines),
        timeout: timeout,
        kinds: script.kinds,
        logInput: false,
        stillWanted: stillWanted,
        expectedVersion: version,
        expectedInstalledAt: installedAt,
        // Refused for an `ai-translate` plugin in `prepareRun`.
        webSession: true,
      ),
      cancel: cancel,
    );
    return switch (outcome) {
      final RunOk ok => _fromOk(ok, installId, lines, to),
      RunScriptError() || RunFailed() => ChunkFailed(
        _fromFault(classifyFault(outcome)!, installId),
      ),
      final RunCancelled c => switch (c.reason) {
        RunCancelReason.caller => const ChunkCancelled(),
        RunCancelReason.pluginChanged => const ChunkRequeue(
          RequeueReason.pluginChanged,
        ),
      },
      RunBusy() => const ChunkRequeue(RequeueReason.busy),
      final RunPaused p => ChunkFailed(TranslationFailure.rateLimited(p.until)),
      final RunNeedsConfig n => ChunkFailed(
        TranslationFailure.needsConfig(n.fieldTitles),
      ),
      final RunUnavailable u => ChunkFailed(switch (u.reason) {
        RunUnavailableReason.notInstalled =>
          const TranslationFailure.pluginGone(),
        RunUnavailableReason.packageUnreadable ||
        RunUnavailableReason.noScript => const TranslationFailure.server(),
      }),
    };
  }

  ChunkResult _fromOk(
    RunOk ok,
    String installId,
    List<String> lines,
    String to,
  ) {
    // A failure inside the run (a caught fetch error, a 429) never discards a
    // good answer, but an answer that is empty, rejected or a pure echo of
    // the source with such a failure behind it is that failure.
    final fault = classifyFault(ok);
    final sticky = fault == null ? null : _fromFault(fault, installId);
    switch (script.read(ok.outputJson, lines, to)) {
      case TranslateRejected(:final reason):
        _runner.reportRejectedOutput(installId, script.name, reason);
        return ChunkFailed(
          sticky ?? const TranslationFailure.invalidResponse(),
        );
      case final TranslateChunk chunk:
        if (chunk.isEcho && sticky != null) return ChunkFailed(sticky);
        return ChunkDone(chunk);
    }
  }

  /// The translation failure of the shared fault. Hosts the plugin could not
  /// reach or was not allowed to, and gone or unservable content, have no
  /// state of their own: shown as a server failure.
  TranslationFailure _fromFault(RunFault fault, String installId) =>
      switch (fault.kind) {
        RunFaultKind.rateLimited => _rateLimited(installId, fault.retryAfter),
        RunFaultKind.quota => const TranslationFailure.quota(),
        RunFaultKind.network ||
        RunFaultKind.timeout => const TranslationFailure.network(),
        RunFaultKind.server ||
        RunFaultKind.blockedHost ||
        RunFaultKind.notConsented ||
        RunFaultKind.invalidRequest ||
        RunFaultKind.gone ||
        RunFaultKind.unsupported ||
        RunFaultKind.restricted ||
        RunFaultKind.live ||
        RunFaultKind.internal => const TranslationFailure.server(),
        RunFaultKind.auth => const TranslationFailure.badKey(),
        RunFaultKind.invalidOutput =>
          const TranslationFailure.invalidResponse(),
      };

  /// The end of the plugin's pause (the runner starts it before it answers);
  /// when it is already over or was never set, [wait] from now, else the
  /// runner's default pause.
  TranslationFailure _rateLimited(String installId, Duration? wait) =>
      TranslationFailure.rateLimited(
        _pauses.until(installId) ?? _now().add(wait ?? defaultRatePause),
      );
}
