import 'dart:async';

import 'package:logging/logging.dart';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/async/download_progress.dart';
import '../../domain/install/prepare_result.dart';

final _log = Logger('update_downloads');

class _Run {
  final cancel = CancelToken();
  var progress = const DownloadProgress.waiting();
}

/// Progress and cancel of the in-place updates of plugins and skins (their ids
/// never collide). Kept apart from the activity snapshots, which would rebuild
/// their readers on every downloaded chunk.
class UpdateDownloads {
  final _runs = <String, _Run>{};
  final _changes = StreamController<Map<String, DownloadProgress>>.broadcast(
    sync: true,
  );

  Map<String, DownloadProgress> get running => Map.unmodifiable({
    for (final MapEntry(:key, :value) in _runs.entries) key: value.progress,
  });

  /// The current value, then every change.
  Stream<Map<String, DownloadProgress>> watch() => Stream.multi((out) {
    out.add(running);
    final sub = _changes.stream.listen(out.add, onDone: out.close);
    out.onCancel = sub.cancel;
  });

  /// Runs [body] as the download of [id]. A cancel answers [cancelled] at once,
  /// without waiting for [body]; [body] must write nothing once its token is
  /// cancelled, and what it ends with afterwards is dropped.
  Future<T> track<T>(
    String id,
    Future<T> Function(CancelToken cancel) body, {
    required T cancelled,
  }) async {
    final run = _runs[id] = _Run();
    _emit();
    final done = Completer<T>();
    final unlisten = run.cancel.listen(() {
      _remove(id, run);
      done.complete(cancelled);
    });
    unawaited(
      Future.sync(() => body(run.cancel)).then(
        (value) {
          if (!done.isCompleted) done.complete(value);
        },
        onError: (Object error, StackTrace stack) {
          if (!done.isCompleted) {
            done.completeError(error, stack);
          } else {
            _log.warning('A cancelled update failed: ${error.runtimeType}');
          }
        },
      ),
    );
    try {
      return await done.future;
    } finally {
      unlisten();
      _remove(id, run);
    }
  }

  /// Shows [progress] on the run of [id] while [result] is coming. Once it has
  /// come the run is installing: there is nothing left to cancel.
  Future<T> follow<T>(
    String id,
    Stream<PrepareProgress> progress,
    Future<T> result,
  ) async {
    final run = _runs[id];
    void show(DownloadProgress next) {
      // A late event of a removed or replaced run is dropped.
      if (run == null || !identical(_runs[id], run)) return;
      if (run.progress == next) return;
      run.progress = next;
      _emit();
    }

    final sub = progress.listen(
      (p) => show(
        p.stage == PrepareStage.downloading
            ? DownloadProgress.downloading(p.done, p.total)
            : const DownloadProgress.installing(),
      ),
    );
    try {
      final value = await result;
      show(const DownloadProgress.installing());
      return value;
    } finally {
      unawaited(sub.cancel());
    }
  }

  /// Does nothing when [id] is not running or is already installing.
  void cancel(String id) {
    final run = _runs[id];
    if (run == null || !run.progress.canCancel) return;
    run.cancel.cancel();
  }

  void _remove(String id, _Run run) {
    if (!identical(_runs[id], run)) return;
    _runs.remove(id);
    _emit();
  }

  void _emit() {
    if (!_changes.isClosed) _changes.add(running);
  }

  void dispose() => unawaited(_changes.close());
}
