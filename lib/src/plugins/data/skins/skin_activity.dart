import 'dart:async';

import '../../domain/skins/skin_install_result.dart';
import '../install/sweep_and_restore.dart' show RestoreAction;
import 'skin_sweeper.dart';

/// One skin's lightweight result in an update-all run (no package bytes;
/// audit 10-R01).
class SkinUpdateOutcome {
  const SkinUpdateOutcome(this.installId, this.name, this.result);

  final String installId;
  final String name;
  final SkinInstallResult result;
}

/// Progress of a skin "update all" run.
class SkinUpdateAllState {
  const SkinUpdateAllState({
    this.running = false,
    this.done = 0,
    this.total = 0,
    this.outcomes = const [],
  });

  final bool running;
  final int done;
  final int total;
  final List<SkinUpdateOutcome> outcomes;

  List<SkinUpdateOutcome> get notUpdated => [
    for (final o in outcomes)
      if (o.result is! SkinInstalled) o,
  ];
}

/// Immutable snapshot of in-memory skin install/restore activity.
class SkinActivitySnapshot {
  const SkinActivitySnapshot({
    this.updating = const {},
    this.missing = const {},
    this.missingScanFailed = false,
    this.updateAll = const SkinUpdateAllState(),
  });

  final Set<String> updating;
  final Map<String, RestoreAction> missing;

  /// True when the most recent missing-package scan failed, so folder presence
  /// is unknown and skins must not be advertised as drawable until a retry
  /// succeeds.
  final bool missingScanFailed;
  final SkinUpdateAllState updateAll;

  SkinActivitySnapshot copyWith({
    Set<String>? updating,
    Map<String, RestoreAction>? missing,
    bool? missingScanFailed,
    SkinUpdateAllState? updateAll,
  }) => SkinActivitySnapshot(
    updating: updating ?? this.updating,
    missing: missing ?? this.missing,
    missingScanFailed: missingScanFailed ?? this.missingScanFailed,
    updateAll: updateAll ?? this.updateAll,
  );
}

/// Observable in-memory state of skin installs, missing folders, and update-all
/// runs. Emits its first value only after [awaitStartupScan] completes.
class SkinActivity {
  SkinActivity();

  var _snapshot = const SkinActivitySnapshot();
  final _changes = StreamController<SkinActivitySnapshot>.broadcast(sync: true);
  final _busy = <String, int>{};
  final _newer = <String>{};

  var _ready = false;
  var _disposed = false;
  var _startupDone = false;
  var _fullScan = false;

  SkinActivitySnapshot get snapshot => _snapshot;

  Stream<SkinActivitySnapshot> watch() {
    late StreamController<SkinActivitySnapshot> out;
    StreamSubscription<SkinActivitySnapshot>? sub;
    out = StreamController<SkinActivitySnapshot>(
      onListen: () {
        if (_ready) out.add(_snapshot);
        sub = _changes.stream.listen(out.add);
      },
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }

  void awaitStartupScan(Future<List<SkinRestoreCandidate>?> scan) {
    scan.then(_applyStartup, onError: (Object _) => _applyStartup(null));
  }

  void _applyStartup(List<SkinRestoreCandidate>? candidates) {
    if (_disposed || _startupDone) return;
    _startupDone = true;
    if (!_fullScan) {
      if (candidates == null) {
        _snapshot = _snapshot.copyWith(missingScanFailed: true);
      } else {
        final missing = {..._snapshot.missing};
        for (final c in candidates) {
          if (!_newer.contains(c.installId)) missing[c.installId] = c.action;
        }
        _snapshot = _snapshot.copyWith(
          missing: missing,
          missingScanFailed: false,
        );
      }
    }
    _newer.clear();
    _ready = true;
    _set(_snapshot);
  }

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

  void clearFor(String installId) {
    if (!_startupDone) _newer.add(installId);
    if (!_snapshot.missing.containsKey(installId)) return;
    _set(
      _snapshot.copyWith(missing: {..._snapshot.missing}..remove(installId)),
    );
  }

  void setMissing(Iterable<SkinRestoreCandidate> candidates) {
    _fullScan = true;
    _ready = true;
    _set(
      _snapshot.copyWith(
        missing: {for (final c in candidates) c.installId: c.action},
        missingScanFailed: false,
      ),
    );
  }

  void setScanFailed() {
    _fullScan = true;
    _ready = true;
    _set(_snapshot.copyWith(missingScanFailed: true));
  }

  void setUpdateAll(SkinUpdateAllState state) =>
      _set(_snapshot.copyWith(updateAll: state));

  void _set(SkinActivitySnapshot next) {
    _snapshot = next;
    if (_ready && !_changes.isClosed) _changes.add(next);
  }

  void dispose() {
    _disposed = true;
    _changes.close();
  }
}
