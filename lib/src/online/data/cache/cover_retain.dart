import 'dart:async';

import 'package:logging/logging.dart';

import '../../../database/app_database.dart';
import '../../../foundation/async/serial_chain.dart';
import '../../../media/domain/remote_covers.dart';
import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../plugins/data/store/plugin_rows.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import 'cover_names.dart';
import 'disk_lru.dart';
import 'library_cover_items.dart';

final _log = Logger('online.cover');

/// The plugin kinds whose covers are cached. Only the playback proxy stays
/// streaming only.
const coverPluginKinds = {
  PluginKind.streaming,
  PluginKind.metadata,
  PluginKind.lyrics,
};

/// What is known about a source's install. [unknown] (a failed read) is never
/// read as live nor as not live: nothing is deleted, nothing is reopened.
enum Liveness { live, notLive, unknown }

class _Folder {
  final chain = SerialChain();
  var pending = 0;
}

/// What happens to a source's cover folder when its install leaves, comes
/// back or was left behind: seal, trim to the covers the library rows still
/// need, reopen, sweep. The covers of a removed plugin cannot be downloaded
/// again, so every step deletes only on proof and nothing on doubt: a
/// database read that fails, or a plugin row that cannot be read, deletes
/// nothing.
///
/// The work of one folder runs one step after the other (a [SerialChain] per
/// folder, dropped when idle), so a reinstall during a trim waits for it.
class CoverRetain {
  CoverRetain({
    required this._lru,
    required this._rows,
    required this._db,
    required this._emit,
    required this._isClosed,
  }) : _outside = Zone.current;

  final DiskLru _lru;
  final PluginRows _rows;
  final AppDatabase _db;
  final void Function(RemoteCoverChange) _emit;
  final bool Function() _isClosed;

  /// The zone of the owner: chain tasks start from it, so no task runs inside
  /// the zone of another task of the same chain.
  final Zone _outside;
  final _folders = <String, _Folder>{};

  /// Per folder, how many drops sealed it: a trim of an older drop stops.
  final _drops = <String, int>{};
  final _work = <Future<void>>{};

  int _epochOf(String group) => _drops[group] ?? 0;

  /// Seals [group] now, synchronously: from here on nothing new goes in.
  void seal(String group) {
    _lru.seal(group);
    _drops[group] = _epochOf(group) + 1;
  }

  /// After the drop of the source [installId] / [account] (already sealed):
  /// trims its folder and tells listeners, once, even when nothing was
  /// deleted: a load the removal cancelled asks again on that event.
  Future<void> afterDrop(String group, String installId, String? account) {
    final epoch = _epochOf(group);
    return _track(() async {
      await _enqueue(group, () => _trim(group, installId, account, epoch));
      if (!_isClosed()) _emit(CoverPurged(group));
    });
  }

  /// Tells listeners that [group] changed with nothing to delete (a plugin
  /// removed and installed again at once): the loads the removal cancelled ask
  /// again.
  Future<void> announce(String group) => _track(() async {
    await Future<void>.value();
    if (!_isClosed()) _emit(CoverPurged(group));
  });

  /// Trims the folder of a source sealed at start.
  Future<void> trimStale(String group, PluginSourceKey source) {
    final epoch = _epochOf(group);
    return _track(
      () => _enqueue(
        group,
        () => _trim(group, source.root, source.account, epoch),
      ),
    );
  }

  /// Purges [group], a folder no live install and no library row owns, unless
  /// a live install turns out to own it. Tells listeners when it purged.
  Future<void> sweep(String group) => _track(() async {
    var purged = false;
    await _enqueue(group, () async {
      if (_isClosed() || _lru.isUnreadable(group)) return;
      try {
        // Read again here: a plugin installed, used and removed since the
        // start has rows now, and the start's lists are old.
        if ((await _liveGroups()).contains(group)) return;
        if ((await _groupsWithRows()).contains(group)) return;
      } on Object catch (e) {
        _log.warning('cover sweep skipped (${e.runtimeType})');
        return;
      }
      await _lru.purgeGroup(group);
      purged = true;
    });
    if (purged && !_isClosed()) _emit(CoverPurged(group));
  });

  /// Completes once [group] is open for the live install [installId] /
  /// [account]: waits for the work queued on the folder, and reopens it (sealed
  /// and dead cleared) when the install is still live then. Answers at once
  /// for an open folder with nothing queued.
  Future<void> open(String group, String installId, String? account) {
    if (!_folders.containsKey(group) && !_lru.needsReopen(group)) {
      _lru.markOwned(group);
      return Future.value();
    }
    final epoch = _epochOf(group);
    return _track(
      () => _enqueue(group, () async {
        if (_isClosed() || _epochOf(group) != epoch) return;
        final answer = await _liveness(installId, account);
        // A newer removal may have sealed the folder while the row was read.
        if (_isClosed() || _epochOf(group) != epoch) return;
        if (answer == Liveness.live) _lru.reopen(group);
      }),
    );
  }

  Future<void> _trim(
    String group,
    String installId,
    String? account,
    int epoch,
  ) async {
    if (_isClosed()) return;
    final Set<String> keep;
    try {
      keep = await libraryCoverItems(
        _db,
        installId: installId,
        account: account,
      );
    } on Object catch (e) {
      _log.warning('cover trim skipped, query failed (${e.runtimeType})');
      return;
    }
    if (_isClosed() || _epochOf(group) != epoch) return;
    final first = await _liveness(installId, account);
    if (_isClosed() || _epochOf(group) != epoch) return;
    if (first == Liveness.live) {
      _lru.reopen(group);
      return;
    }
    if (first == Liveness.unknown) return; // stays sealed, nothing deleted
    var last = first;
    final done = await _lru.trim(group, keep, () async {
      if (_isClosed() || _epochOf(group) != epoch) return true;
      last = await _liveness(installId, account);
      return last != Liveness.notLive;
    });
    if (!done && !_isClosed() && _epochOf(group) == epoch) {
      // Reopen only on a proven live row.
      if (last == Liveness.live) _lru.reopen(group);
    }
  }

  /// Whether the source [installId] / [account] has a live install now, read
  /// fresh. A manifest that does not parse still counts as live; a row that
  /// cannot be read is [Liveness.unknown].
  Future<Liveness> _liveness(String installId, String? account) async {
    try {
      final row = await _rows.liveById(installId);
      final live =
          row != null &&
          coverPluginKinds.contains(row.pluginKind) &&
          pluginSourceAccount(row) == account;
      return live ? Liveness.live : Liveness.notLive;
    } on Object catch (e) {
      _log.warning('cover live check failed (${e.runtimeType})');
      return Liveness.unknown;
    }
  }

  /// The folders of every live row of [coverPluginKinds], parsed or not.
  /// Throws when the rows cannot be read.
  Future<Set<String>> _liveGroups() async => {
    for (final row in await _rows.live())
      if (coverPluginKinds.contains(row.pluginKind))
        coverGroupName(row.installId, pluginSourceAccount(row)),
  };

  /// The folders of every source that still has track rows. Throws when the
  /// library cannot be read.
  Future<Set<String>> _groupsWithRows() async => {
    for (final s in await pluginSourcesWithTracks(_db))
      coverGroupName(s.root, s.account),
  };

  Future<void> _enqueue(String group, Future<void> Function() task) async {
    if (_isClosed()) return;
    final folder = _folders.putIfAbsent(group, _Folder.new);
    folder.pending++;
    try {
      await _outside.run(() => folder.chain.run(task));
    } on Object catch (e) {
      if (!_isClosed()) {
        _log.warning('cover folder work failed (${e.runtimeType})');
      }
    } finally {
      if (--folder.pending == 0 && identical(_folders[group], folder)) {
        _folders.remove(group);
      }
    }
  }

  Future<void> _track(Future<void> Function() work) {
    final f = work();
    _work.add(f);
    unawaited(f.whenComplete(() => _work.remove(f)).catchError((_) {}));
    return f;
  }

  /// Completes when every step queued so far has ended.
  Future<void> whenIdle() async {
    while (_work.isNotEmpty) {
      await Future.wait(_work.toList());
    }
  }

  /// No new step; the running ones end.
  Future<void> close() async {
    await Future.wait([
      for (final f in _folders.values.toList()) f.chain.close(),
    ]);
  }
}
