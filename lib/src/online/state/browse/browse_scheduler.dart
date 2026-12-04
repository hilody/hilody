import 'dart:async';

import 'package:logging/logging.dart';

import '../../../plugins/data/run/run_cancel.dart';

final _log = Logger('online.browse');

/// Which kind of request a task is; a smaller index goes first.
enum BrowseLane { first, next, lazy }

/// The tab index of the `home` request itself.
const homeTab = -1;

/// One request of the page. [tab] is [homeTab] for `home`; [section] is set
/// only in the [BrowseLane.lazy] lane. [run] does the call and applies its
/// answer; it must not throw (the scheduler logs the type and goes on).
class BrowseTask {
  BrowseTask({
    required this.tab,
    required this.lane,
    this.section,
    required this.run,
  });

  final int tab;
  final BrowseLane lane;
  final int? section;
  final Future<void> Function(RunCancel cancel) run;

  bool sameAs(int tab, BrowseLane lane, int? section) =>
      this.tab == tab && this.lane == lane && this.section == section;
}

/// Holds the requests of one source page and submits **one** run at a time.
///
/// The install queue below gives no "started" signal, so anything it has
/// accepted can no longer be taken back. Everything else waits here, where a
/// tab switch or a section leaving the screen can drop it for free. Order:
/// first load or refresh, then the next page, then lazy sections in the
/// order they were asked for. A run in flight is never cancelled, except by
/// [dispose].
///
/// Holds no provider state: [pause] and [resume] are safe in Riverpod's
/// life-cycle callbacks.
class BrowseScheduler {
  final _waiting = <BrowseTask>[];
  final _parked = <BrowseTask>[];
  RunCancel? _running;
  bool _paused = false;
  bool _disposed = false;

  /// A run was submitted and has not finished.
  bool get busy => _running != null;
  bool get paused => _paused;
  int get waitingCount => _waiting.length + _parked.length;

  /// Queues [task] and starts it when nothing runs. A task like one already
  /// waiting is ignored. Returns whether it was queued.
  bool request(BrowseTask task) {
    if (_disposed) return false;
    final same = _waiting
        .followedBy(_parked)
        .any((t) => t.sameAs(task.tab, task.lane, task.section));
    if (same) return false;
    (_paused ? _parked : _waiting).add(task);
    _pump();
    return true;
  }

  /// Drops the waiting tasks of [tab]; returns them so the caller can put
  /// the tab's state back.
  List<BrowseTask> dropTab(int tab) {
    final dropped = <BrowseTask>[];
    for (final list in [_waiting, _parked]) {
      dropped.addAll(list.where((t) => t.tab == tab));
      list.removeWhere((t) => t.tab == tab);
    }
    return dropped;
  }

  /// Drops every waiting task (the page starts over).
  void dropAll() {
    _waiting.clear();
    _parked.clear();
  }

  /// Drops the waiting lazy task of [section]; false when none waits (it may
  /// be running: that one is kept).
  bool dropLazy(int tab, int section) {
    var found = false;
    for (final list in [_waiting, _parked]) {
      final before = list.length;
      list.removeWhere((t) => t.sameAs(tab, BrowseLane.lazy, section));
      found = found || list.length != before;
    }
    return found;
  }

  /// Nothing new is submitted until [resume]; waiting tasks are kept aside.
  void pause() {
    if (_paused) return;
    _paused = true;
    _parked.addAll(_waiting);
    _waiting.clear();
  }

  /// Puts the parked tasks back and continues after the callback returns.
  void resume() {
    if (!_paused) return;
    _paused = false;
    _waiting.addAll(_parked);
    _parked.clear();
    scheduleMicrotask(_pump);
  }

  /// Cancels the run in flight and forgets everything waiting.
  void dispose() {
    _disposed = true;
    _waiting.clear();
    _parked.clear();
    _running?.cancel();
    _running = null;
  }

  void _pump() {
    if (_disposed || _paused || _running != null || _waiting.isEmpty) return;
    var best = 0;
    for (var i = 1; i < _waiting.length; i++) {
      // Stable: an earlier request wins a tie in the lane.
      if (_waiting[i].lane.index < _waiting[best].lane.index) best = i;
    }
    final task = _waiting.removeAt(best);
    final cancel = _running = RunCancel();
    unawaited(_submit(task, cancel));
  }

  Future<void> _submit(BrowseTask task, RunCancel cancel) async {
    try {
      await task.run(cancel);
    } on Object catch (e, st) {
      _log.severe('browse task crashed: ${e.runtimeType}', null, st);
    } finally {
      if (identical(_running, cancel)) {
        _running = null;
        _pump();
      }
    }
  }
}
