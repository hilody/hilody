import 'dart:async';

import 'package:logging/logging.dart';

import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/failure/online_failure.dart';

/// Which load of a paged page. [refresh] is the first page again while the
/// page keeps its rows: it runs like [first] (no token) but its owner applies
/// it differently.
enum PagedLoad { first, next, refresh }

/// The run core of a page that loads a first answer, then `next` pages, one
/// run at a time: generation, cancel, pause while covered, owed loads, one
/// silent retry when the plugin changed. It holds no state of the page; the
/// owner gives it callbacks.
///
/// A newer load drops the answer of an older one. While paused (the page is
/// covered) no new run starts; the run in flight finishes, and what was asked
/// meanwhile runs on [resume]. [pause] only flips a flag, so Riverpod's
/// life-cycle callbacks may call it.
class PagedRuns<R> {
  PagedRuns({
    required String logName,
    required this.call,
    required this.nextToken,
    required this.canRunNext,
    required this.apply,
    required this.isMounted,
  }) : _log = Logger(logName);

  /// One run of the plugin script ([next] is null for the first page).
  final Future<OnlineResult<R>> Function(String? next, RunCancel cancel) call;

  /// The `next` token of the page as it is when a `next` run launches (read
  /// at launch, not when the load was asked).
  final String? Function() nextToken;

  /// Whether a `next` load can run now. An owed `next` stays owed while this
  /// is false (the page is not loaded yet).
  final bool Function() canRunNext;

  /// Puts an answer into the page state; called only for the newest load.
  final void Function(PagedLoad kind, OnlineResult<R> result) apply;

  final bool Function() isMounted;

  /// Crashes are logged here (the type only), under the owner's name.
  final Logger _log;

  RunCancel? _cancel;
  int _gen = 0;
  int _pluginRetries = 0;
  bool _paused = false;
  bool _disposed = false;
  PagedLoad? _owed;
  final _waiters = <Completer<void>>[];

  /// Starts a load; drops the run in flight. The caller writes its own
  /// loading state first.
  void start(PagedLoad kind) {
    _pluginRetries = 0;
    _start(kind);
  }

  /// A future that completes when the load just started settles (at once
  /// when it waits for the page to be seen again).
  Future<void> settled() {
    if (_owed != null) return Future.value();
    final done = Completer<void>();
    _waiters.add(done);
    return done.future;
  }

  void pause() => _paused = true;

  /// The page is seen again: runs what was asked while it was covered.
  void resume() {
    _paused = false;
    scheduleMicrotask(() {
      if (_disposed || !isMounted() || _paused) return;
      final kind = _owed;
      if (kind == null) return;
      if (kind == PagedLoad.next && !canRunNext()) return;
      _owed = null;
      unawaited(_launch(kind));
    });
  }

  void dispose() {
    _disposed = true;
    _owed = null;
    _gen++;
    _cancel?.cancel();
    _cancel = null;
    _settle();
  }

  void _start(PagedLoad kind) {
    if (_disposed) return;
    _gen++;
    _cancel?.cancel();
    _cancel = null;
    if (_paused) {
      _owed = kind;
      return;
    }
    _owed = null;
    unawaited(_launch(kind));
  }

  Future<void> _launch(PagedLoad kind) async {
    final cancel = _cancel = RunCancel();
    final gen = _gen;
    final token = kind == PagedLoad.next ? nextToken() : null;
    OnlineResult<R> result;
    try {
      result = await Future.sync(() => call(token, cancel));
    } on Object catch (e, st) {
      // The type only: a message may hold the id.
      _log.severe('load crashed: ${e.runtimeType}', null, st);
      result = OnlineFailed<R>(const OnlineFailure(OnlineFailureKind.internal));
    }
    // A newer load owns the page now (and settles its own waiters).
    if (gen != _gen || !isMounted()) return;
    if (result case OnlineFailed(:final failure)
        when failure.kind == OnlineFailureKind.pluginChanged &&
            _pluginRetries < 1) {
      // The plugin was updated under the run: one silent retry.
      _pluginRetries++;
      _start(kind);
      return;
    }
    apply(kind, result);
    _settle();
  }

  void _settle() {
    final done = [..._waiters];
    _waiters.clear();
    for (final c in done) {
      if (!c.isCompleted) c.complete();
    }
  }
}
