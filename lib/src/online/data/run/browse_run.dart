import '../../../plugins/data/run/plugin_runner.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/domain/run/run_request.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/failure/online_failure.dart';
import 'ai_run_options.dart';
import 'install_run_queue.dart';
import 'run_finish.dart';
import 'streaming_run_client.dart' show pageRunTimeout;

/// Scripts the contract fixes: they have their own client calls and are
/// never reached through a plugin-given script name.
const _ownCalls = {'search', 'stream', 'autocomplete', 'lyrics'};

/// The pages that may show the signed-in user's own content.
const _sessionScripts = {'home', 'tab'};

/// Runs the browse scripts of an install: non-priority and preemptible (the
/// current track's `stream` may cut a run), input never logged. Nothing
/// runs when the install is locked or the lock state cannot be read (fail
/// closed).
class BrowseRunner {
  const BrowseRunner(
    this._runner,
    this._queue,
    this._lockedIds,
    this._refreshAlbums,
  );

  final RefreshAlbums? _refreshAlbums;

  final PluginRunner _runner;
  final InstallRunQueue _queue;
  final Future<Set<String>> Function() _lockedIds;

  /// Runs [script] with [input] and reads its output. Throws [ArgumentError]
  /// for a script that has its own client call.
  Future<OnlineResult<T>> call<T>(
    DeclaredScripts scripts,
    String script,
    Object? input,
    Future<T> Function(String json) read,
    RunCancel cancel, {
    bool Function(T value)? isEmpty,
    String? Function(T value)? notes,
    AiRunOptions? aiOptions,
  }) {
    if (_ownCalls.contains(script)) {
      throw ArgumentError('$script has its own client call');
    }
    return _run<T>(
      scripts,
      script,
      input,
      read,
      cancel,
      isEmpty,
      notes,
      aiOptions,
    );
  }

  Future<OnlineResult<T>> _run<T>(
    DeclaredScripts scripts,
    String script,
    Object? input,
    Future<T> Function(String json) read,
    RunCancel cancel,
    bool Function(T value)? isEmpty,
    String? Function(T value)? notes,
    AiRunOptions? aiOptions,
  ) {
    final installId = scripts.installId;
    final request = PluginRunRequest(
      installId: installId,
      script: script,
      input: input,
      timeout: pageRunTimeout,
      kinds: const {PluginKind.streaming},
      logInput: false,
      // The user's own look at the front page and its tabs; never an AI run.
      webSession: aiOptions == null && _sessionScripts.contains(script),
    );
    return runQueuedOnline<T>(
      queue: _queue,
      runner: _runner,
      installId: installId,
      request: request,
      lockedIds: _lockedIds,
      cancel: cancel,
      aiOptions: aiOptions,
      finish: (outcome) => finishOnlineRun<T>(
        _runner,
        installId,
        script,
        outcome,
        OnlineScriptRole.page,
        read,
        isEmpty: isEmpty,
        notes: notes,
        readerErrorUsesSticky: true,
        refreshAlbums: (aiOptions?.refreshAlbums ?? true)
            ? _refreshAlbums
            : null,
      ),
    );
  }
}
