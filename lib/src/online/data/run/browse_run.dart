import '../../../plugins/data/run/plugin_runner.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import '../../../plugins/domain/run/run_request.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/failure/online_failure.dart';
import 'install_run_queue.dart';
import 'run_finish.dart';
import 'streaming_run_client.dart' show pageRunTimeout;

/// Scripts the contract fixes: they have their own client calls and are
/// never reached through a plugin-given script name.
const _ownCalls = {'search', 'stream', 'autocomplete', 'lyrics'};

/// Runs the browse scripts of an install: non-priority and preemptible (the
/// current track's `stream` may cut a run once), input never logged. Nothing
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
  }) {
    if (_ownCalls.contains(script)) {
      throw ArgumentError('$script has its own client call');
    }
    return _run<T>(scripts, script, input, read, cancel, isEmpty, notes);
  }

  Future<OnlineResult<T>> _run<T>(
    DeclaredScripts scripts,
    String script,
    Object? input,
    Future<T> Function(String json) read,
    RunCancel cancel,
    bool Function(T value)? isEmpty,
    String? Function(T value)? notes,
  ) async {
    final installId = scripts.installId;
    if (await _isLocked(installId)) return _noScript<T>();
    final request = PluginRunRequest(
      installId: installId,
      script: script,
      input: input,
      timeout: pageRunTimeout,
      kinds: const {PluginKind.streaming},
      logInput: false,
    );
    final result = await _queue.run(
      installId,
      // Checked again: the turn may come long after the first check.
      (turn) async => await _isLocked(installId)
          ? const RunUnavailable(RunUnavailableReason.noScript)
          : await _runner.run(request, cancel: turn),
      preemptedIf: endedByCaller,
      cancel: cancel,
    );
    return finishQueued(
      result,
      (outcome) => finishOnlineRun<T>(
        _runner,
        installId,
        script,
        outcome,
        OnlineScriptRole.page,
        read,
        isEmpty: isEmpty,
        notes: notes,
        readerErrorUsesSticky: true,
        refreshAlbums: _refreshAlbums,
      ),
    );
  }

  /// A lock state that cannot be read counts as locked (fail closed).
  Future<bool> _isLocked(String installId) async {
    try {
      return (await _lockedIds()).contains(installId);
    } on Object {
      return true;
    }
  }
}

OnlineResult<T> _noScript<T>() =>
    OnlineFailed<T>(OnlineFailure(OnlineFailureKind.noScript));
