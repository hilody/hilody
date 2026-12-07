import 'dart:async';

import 'package:logging/logging.dart';

import '../../../database/app_database.dart';
import '../../../database/tables.dart' show PluginRow;
import '../../../media/domain/remote_covers.dart';
import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../plugins/data/store/plugin_rows.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../proxy/install_view.dart';
import '../proxy/install_watcher.dart';
import 'cover_failures.dart';
import 'cover_names.dart';
import 'cover_retain.dart';
import 'disk_lru.dart';
import 'library_cover_items.dart';

final _log = Logger('online.cover');

/// The folder of one live streaming row, from the raw row (a manifest that
/// does not parse still has one).
typedef _Owner = ({String group, String? account, int installedAt});

/// The installs the cover cache works for: the live views, the folder each
/// one's covers go to, what the start does with every folder and what a
/// removal does. A removed install's folder is sealed and trimmed to the
/// covers library rows still need ([CoverRetain]); it is never deleted whole
/// while a row needs it.
///
/// Which folders exist is decided in one place, [_noteFolders], from the raw
/// plugin rows: a folder in the last snapshot and not in this one is sealed
/// at once and trimmed, also when its manifest never parsed. The watcher's
/// drop only cancels jobs and forgets failures.
class CoverInstalls {
  CoverInstalls({
    required PluginRows rows,
    required AppDatabase database,
    required this._lru,
    required this._memory,
    required void Function(RemoteCoverChange) emit,
    required this._cancelJobsOf,
    required this._isClosed,
  }) : _rows = rows,
       _db = database {
    _retain = CoverRetain(
      lru: _lru,
      rows: rows,
      db: database,
      emit: emit,
      isClosed: _isClosed,
    );
    _watcher = InstallWatcher(rows, onDrop: _onDrop);
    _noting = rows.watchLive().listen(
      _noteFolders,
      onError: (Object e) =>
          _log.warning('cover folders watch failed (${e.runtimeType})'),
    );
    ready = _init();
  }

  final PluginRows _rows;
  final AppDatabase _db;
  final DiskLru _lru;
  final CoverFailureMemory _memory;
  final void Function(String) _cancelJobsOf;
  final bool Function() _isClosed;
  late final InstallWatcher _watcher;
  late final CoverRetain _retain;
  late final StreamSubscription<List<PluginRow>> _noting;
  Future<void>? _startWork;

  /// The folders of the last plugin snapshot, by install id; null before
  /// the first one.
  Map<String, _Owner>? _last;

  /// Done once the first plugin snapshot arrived, every folder is open or
  /// sealed and the cache folder was read. Does not wait for the trimming of
  /// sealed folders or the sweep. Never fails.
  late final Future<void> ready;

  InstallView? view(String installId) => _watcher.view(installId);

  static String groupOfView(InstallView v) =>
      coverGroupName(v.installId, v.account);

  /// The current folder name of [installId], or '' when it is not live.
  String groupOf(String installId) {
    final v = _watcher.view(installId);
    return v == null ? '' : groupOfView(v);
  }

  /// Completes once the folder of the live install [v] accepts new files
  /// (reopened when it was sealed or dead, after any trim running on it).
  Future<void> openFolder(InstallView v) =>
      _retain.open(groupOfView(v), v.installId, v.account);

  /// Completes when the start work and every trim queued so far have ended.
  Future<void> whenIdle() async {
    await ready;
    final work = _startWork;
    if (work != null) await work;
    await _retain.whenIdle();
  }

  /// Opens the folders of the live installs, seals the ones a removed plugin
  /// left rows for, reads the cache folder; the trimming and the sweep run
  /// after [ready]. A failed read of the plugin rows or of the library
  /// deletes nothing at all.
  Future<void> _init() async {
    Set<String>? keep;
    var stale = const <String, PluginSourceKey>{};
    try {
      await _watcher.ready;
      final live = await _rows.live();
      final owners = _ownersOf(live);
      final owned = {for (final o in owners.values) o.group};
      _last ??= owners;
      for (final group in owned) {
        _lru.markOwned(group);
      }
      final found = <String, PluginSourceKey>{};
      for (final s in await pluginSourcesWithTracks(_db)) {
        final group = coverGroupName(s.root, s.account);
        if (!owned.contains(group)) found[group] = s;
      }
      for (final group in found.keys) {
        _lru.seal(group);
      }
      keep = owned;
      stale = found;
    } on Object catch (e) {
      _log.warning('cover cache start failed (${e.runtimeType})');
    }
    try {
      await _lru.scan();
    } on Object catch (e) {
      _log.warning('cover cache scan failed (${e.runtimeType})');
    }
    if (keep != null && !_isClosed()) {
      _startWork = _startWorkOf(keep, stale);
    }
  }

  static Map<String, _Owner> _ownersOf(List<PluginRow> rows) => {
    for (final row in rows)
      if (row.pluginKind == PluginKind.streaming)
        row.installId: (
          group: coverGroupName(row.installId, pluginSourceAccount(row)),
          account: pluginSourceAccount(row),
          installedAt: row.installedAt,
        ),
  };

  /// One plugin snapshot: folders that are owned now count against the live
  /// cap; a folder of the last snapshot that is not owned any more is sealed
  /// now and trimmed; a repository plugin removed and installed again in one
  /// snapshot keeps its live folder and only announces it.
  void _noteFolders(List<PluginRow> rows) {
    if (_isClosed()) return;
    final next = _ownersOf(rows);
    final prev = _last;
    _last = next;
    for (final o in next.values) {
      _lru.markOwned(o.group);
    }
    if (prev == null) return;
    for (final MapEntry(key: id, value: old) in prev.entries) {
      final now = next[id];
      if (now != null &&
          now.group == old.group &&
          now.installedAt == old.installedAt) {
        continue;
      }
      // Idempotent: the watcher cancelled them too, in whichever order.
      _cancelJobsOf(id);
      _memory.forgetInstall(id);
      if (now != null && now.group == old.group) {
        unawaited(_retain.announce(old.group));
      } else {
        _retain.seal(old.group);
        unawaited(_retain.afterDrop(old.group, id, old.account));
      }
    }
  }

  /// Trims every sealed folder, then purges the folders nothing owns.
  Future<void> _startWorkOf(
    Set<String> keep,
    Map<String, PluginSourceKey> stale,
  ) async {
    try {
      for (final MapEntry(key: group, value: source) in stale.entries) {
        await _retain.trimStale(group, source);
      }
      final others = {...await _lru.knownGroups()}
        ..removeAll(keep)
        ..removeAll(stale.keys);
      for (final group in others) {
        await _retain.sweep(group);
      }
    } on Object catch (e) {
      _log.warning('cover cache start work failed (${e.runtimeType})');
    }
  }

  void _onDrop(String installId) {
    if (_isClosed()) return;
    _cancelJobsOf(installId);
    _memory.forgetInstall(installId);
  }

  Future<void> close() async {
    await _noting.cancel();
    await _watcher.close();
    await _retain.close();
  }
}
