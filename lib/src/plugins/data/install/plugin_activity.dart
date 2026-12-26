import 'dart:async';

import '../../domain/install/install_result.dart';
import 'sweep_and_restore.dart';

/// One plugin's result in an update-all run.
class UpdateOutcome {
  const UpdateOutcome(this.installId, this.name, this.result);

  final String installId;
  final String name;
  final InstallResult result;
}

/// How far the "update all" run is. [total] is known once the run starts.
class UpdateAllState {
  const UpdateAllState({
    this.running = false,
    this.done = 0,
    this.total = 0,
    this.outcomes = const [],
    this.stopped = false,
  });

  final bool running;
  final int done;
  final int total;

  /// The run broke off before it looked at every plugin.
  final bool stopped;

  /// One outcome per plugin the run looked at, in order.
  final List<UpdateOutcome> outcomes;

  /// The outcomes that are not a write: failures and the ones skipped for
  /// review.
  List<UpdateOutcome> get notUpdated => [
    for (final o in outcomes)
      if (o.result is! Installed) o,
  ];
}

/// An immutable view of what the services are doing and what they know that
/// is not in the database.
class PluginActivitySnapshot {
  const PluginActivitySnapshot({
    this.updating = const {},
    this.needsReview = const {},
    this.missing = const {},
    this.updateAll = const UpdateAllState(),
  });

  /// Plugins being installed, updated or repaired right now.
  final Set<String> updating;

  /// Plugins whose update waits for the user ("Cần xem") because a download
  /// turned out to add hosts. Updates the catalog already shows as adding
  /// hosts are not listed here (they come from the catalog itself).
  final Set<String> needsReview;

  /// Live plugins whose package folder is missing, by what they need.
  final Map<String, RestoreAction> missing;
  final UpdateAllState updateAll;

  PluginActivitySnapshot copyWith({
    Set<String>? updating,
    Set<String>? needsReview,
    Map<String, RestoreAction>? missing,
    UpdateAllState? updateAll,
  }) => PluginActivitySnapshot(
    updating: updating ?? this.updating,
    needsReview: needsReview ?? this.needsReview,
    missing: missing ?? this.missing,
    updateAll: updateAll ?? this.updateAll,
  );
}

/// The in-memory state of the install services, observable. The services
/// write it; the derived providers read [watch].
///
/// [watch] has no value until the startup scan of the package folders has
/// landed (see [awaitStartupScan]), so nobody reads "no folder is missing"
/// before anyone looked. What is set meanwhile (updating, review flags,
/// update-all progress) is kept and arrives with the first value.
class PluginActivity {
  PluginActivity();

  var _snapshot = const PluginActivitySnapshot();
  final _changes = StreamController<PluginActivitySnapshot>.broadcast(
    sync: true,
  );
  final _busy = <String, int>{};

  var _ready = false;
  var _disposed = false;
  var _startupDone = false;

  /// A full scan ([setMissing]) ran: the startup list can only be older.
  var _fullScan = false;

  /// Plugins whose state became known after the startup scan was taken (a
  /// write, or what the gate saw) until that list is applied: the list must
  /// not overwrite them.
  final _newer = <String>{};
  var _stamp = 0;

  PluginActivitySnapshot get snapshot => _snapshot;

  /// Changes whenever the facts about missing folders may have moved (a
  /// write that clears a plugin, a scan, an adoption). A reader that looked at
  /// the disk hands it back to [adoptFolderState]: a look that began before a
  /// change is dropped.
  int get stamp => _stamp;

  /// The current snapshot (once the first scan landed), then every change.
  Stream<PluginActivitySnapshot> watch() {
    late StreamController<PluginActivitySnapshot> out;
    StreamSubscription<PluginActivitySnapshot>? sub;
    out = StreamController<PluginActivitySnapshot>(
      onListen: () {
        if (_ready) out.add(_snapshot);
        sub = _changes.stream.listen(out.add);
      },
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }

  /// Takes the first queue job's scan as the first value, without any
  /// reinstall or download. A scan that fails counts as an empty one (the
  /// activity opens with nothing missing; a later scan or look corrects it).
  /// Plugins written, removed or found by a newer scan meanwhile keep their
  /// newer state.
  void awaitStartupScan(Future<List<RestoreCandidate>> scan) {
    scan.then(_applyStartup, onError: (Object _) => _applyStartup(const []));
  }

  void _applyStartup(List<RestoreCandidate> candidates) {
    if (_disposed || _startupDone) return;
    _startupDone = true;
    if (!_fullScan) {
      final missing = {..._snapshot.missing};
      for (final c in candidates) {
        if (!_newer.contains(c.installId)) missing[c.installId] = c.action;
      }
      _stamp++;
      _snapshot = _snapshot.copyWith(missing: missing);
    }
    _newer.clear();
    _ready = true;
    _set(_snapshot);
  }

  /// Runs [body] with [installId] marked as updating (counted, so two runs
  /// for one id keep it marked until both end).
  Future<T> track<T>(String installId, Future<T> Function() body) async {
    _busy[installId] = (_busy[installId] ?? 0) + 1;
    _set(_snapshot.copyWith(updating: {..._busy.keys}));
    try {
      return await body();
    } finally {
      final left = (_busy[installId] ?? 1) - 1;
      left <= 0 ? _busy.remove(installId) : _busy[installId] = left;
      _set(_snapshot.copyWith(updating: {..._busy.keys}));
    }
  }

  void flagReview(String installId) => _set(
    _snapshot.copyWith(needsReview: {..._snapshot.needsReview, installId}),
  );

  /// Forgets everything remembered about [installId] (installed, updated or
  /// removed).
  void clearFor(String installId) {
    _stamp++;
    if (!_startupDone) _newer.add(installId);
    if (!_snapshot.needsReview.contains(installId) &&
        !_snapshot.missing.containsKey(installId)) {
      return;
    }
    _set(
      _snapshot.copyWith(
        needsReview: {..._snapshot.needsReview}..remove(installId),
        missing: {..._snapshot.missing}..remove(installId),
      ),
    );
  }

  /// Replaces the plugins known to miss their folder (a fresh scan).
  void setMissing(Iterable<RestoreCandidate> candidates) {
    _fullScan = true;
    _stamp++;
    _ready = true;
    _set(
      _snapshot.copyWith(
        missing: {for (final c in candidates) c.installId: c.action},
      ),
    );
  }

  /// Takes what a look at the disk found for some plugins ([seen]: the action
  /// the plugin needs when its folder is missing, null when it is there), for
  /// those plugins only. Does nothing, and tells nobody, when it agrees with
  /// what is known, or when [stamp] is no longer current.
  void adoptFolderState(int stamp, Map<String, RestoreAction?> seen) {
    if (_disposed || stamp != _stamp) return;
    final missing = {..._snapshot.missing};
    var changed = false;
    for (final MapEntry(key: id, value: action) in seen.entries) {
      // A plugin being written is not judged: its folder is mid-switch.
      if (_busy.containsKey(id)) continue;
      if (!_startupDone) _newer.add(id);
      if (action == null) {
        changed |= missing.remove(id) != null;
      } else if (!missing.containsKey(id)) {
        missing[id] = action;
        changed = true;
      }
    }
    if (!changed) return;
    _stamp++;
    _set(_snapshot.copyWith(missing: missing));
  }

  void setUpdateAll(UpdateAllState state) =>
      _set(_snapshot.copyWith(updateAll: state));

  void _set(PluginActivitySnapshot next) {
    _snapshot = next;
    if (_ready && !_changes.isClosed) _changes.add(next);
  }

  void dispose() {
    _disposed = true;
    _changes.close();
  }
}
