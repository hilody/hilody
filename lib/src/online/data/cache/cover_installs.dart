import 'dart:async';

import 'package:logging/logging.dart';

import '../../../media/domain/remote_covers.dart';
import '../../../plugins/data/store/plugin_rows.dart';
import '../proxy/install_view.dart';
import '../proxy/install_watcher.dart';
import 'cover_failures.dart';
import 'cover_names.dart';
import 'disk_lru.dart';

final _log = Logger('online.cover');

/// The installs the cover cache works for: the live views, the folder each
/// one's covers go to, the sweep at start and the purge when one is removed.
class CoverInstalls {
  CoverInstalls({
    required PluginRows rows,
    required this._lru,
    required this._memory,
    required this._emit,
    required this._cancelJobsOf,
    required this._isClosed,
  }) : _rows = rows {
    _watcher = InstallWatcher(rows, onDrop: _onDrop);
    ready = _init();
  }

  final PluginRows _rows;
  final DiskLru _lru;
  final CoverFailureMemory _memory;
  final void Function(RemoteCoverChange) _emit;
  final void Function(String) _cancelJobsOf;
  final bool Function() _isClosed;
  late final InstallWatcher _watcher;

  /// The folder each install's covers go to now.
  final _known = <String, String>{};

  /// Done once the first plugin snapshot arrived, stale folders were swept
  /// and the cache folder was read. Never fails.
  late final Future<void> ready;

  InstallView? view(String installId) => _watcher.view(installId);

  static String groupOfView(InstallView v) =>
      coverGroupName(v.installId, v.installedAt);

  /// The current folder name of [installId], or '' when it is not live.
  String groupOf(String installId) {
    final v = _watcher.view(installId);
    return v == null ? '' : groupOfView(v);
  }

  /// Notes the folder now in use for [installId].
  void record(String installId, String group) => _known[installId] = group;

  /// Deletes every folder that is not a live install generation (left by a
  /// plugin removed or replaced while the app was closed), reads the folder.
  Future<void> _init() async {
    try {
      await _watcher.ready;
      final rows = await _rows.watchLive().first;
      final keep = <String>{};
      for (final row in rows) {
        final v = viewOf(row, _rows.manifestOf(row));
        if (v == null) continue;
        final group = groupOfView(v);
        _known[v.installId] = group;
        keep.add(group);
      }
      for (final group in await _lru.sweep(keep)) {
        _emitUnlessClosed(CoverPurged(group));
      }
    } on Object catch (e) {
      _log.warning('cover cache start failed (${e.runtimeType})');
    }
    try {
      await _lru.scan();
    } on Object catch (e) {
      _log.warning('cover cache scan failed (${e.runtimeType})');
    }
  }

  void _emitUnlessClosed(RemoteCoverChange c) {
    if (!_isClosed()) _emit(c);
  }

  void _onDrop(String installId) {
    if (_isClosed()) return;
    _cancelJobsOf(installId);
    _memory.forgetInstall(installId);
    // Read before any await: a job of the next generation may overwrite it.
    unawaited(_purgeDropped(installId, _known[installId]));
  }

  Future<void> _purgeDropped(String installId, String? dropped) async {
    try {
      await ready;
      if (_isClosed()) return;
      final old = dropped ?? _known[installId];
      final v = _watcher.view(installId);
      final current = v == null ? null : groupOfView(v);
      if (current == null) {
        _known.remove(installId);
      } else {
        _known[installId] = current;
      }
      if (old == null || old == current) return;
      await _lru.purgeGroup(old);
      _emitUnlessClosed(CoverPurged(old));
    } on Object catch (e) {
      _log.warning('cover purge failed (${e.runtimeType})');
    }
  }

  Future<void> close() => _watcher.close();
}
