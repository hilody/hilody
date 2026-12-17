import 'dart:async';

import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../../../../database/database.dart';
import '../../../../storage/data/subsonic/subsonic_client.dart';
import '../../../../storage/data/subsonic/subsonic_provider.dart';
import '../../../../storage/domain/cloud/storage_provider.dart';
import '../cloud_account_repository.dart' show CloudFactory;
import '../cloud_address.dart';
import '../cloud_credentials.dart';

final _log = Logger('cloud.sessions');

/// Snapshot of a live cloud account's playback readiness.
typedef CloudLiveAccount = ({
  String uid,
  String kind,
  String name,
  bool needsLogin,
});

class _Entry {
  _Entry({
    required this.source,
    required this.mount,
    required this.connectionKey,
  });

  final Source source;
  final SourceMount mount;
  final Object connectionKey;
  StorageProvider? provider;
}

/// In-memory session registry of live cloud accounts and their cached
/// [StorageProvider] instances.
///
/// Follows the database `sources` and `source_mounts` tables so edits,
/// credential updates, removals and revives take effect without network calls
/// on the resolver path. Viewed-account preferences are ignored: every live
/// account can play, serve lyrics and refresh metadata.
class CloudAccountSessions {
  CloudAccountSessions(
    this._db,
    this._factory, {
    required this.isNeedsLogin,
    required this.onAuthFailed,
  }) {
    final query =
        _db.select(_db.sources).join([
          innerJoin(
            _db.sourceMounts,
            _db.sourceMounts.sourceId.equalsExp(_db.sources.id),
          ),
        ])..where(
          _db.sources.kind.isIn([SourceKind.subsonic, SourceKind.webdav]) &
              _db.sources.deletedAt.isNull(),
        );
    _sub = query.watch().listen(_onRows, onError: _onError);
  }

  final AppDatabase _db;
  final CloudFactory _factory;
  final bool Function(String uid) isNeedsLogin;
  final void Function(String uid) onAuthFailed;

  final _entries = <String, _Entry>{};
  final _dropListeners = <void Function(String uid)>{};
  final _ready = Completer<void>();
  StreamSubscription<List<TypedResult>>? _sub;
  bool _closed = false;

  bool get isReady => _ready.isCompleted;
  Future<void> get ready => _ready.future;

  void Function() addDropListener(void Function(String uid) listener) {
    _dropListeners.add(listener);
    return () => _dropListeners.remove(listener);
  }

  CloudLiveAccount? live(String uid) {
    final entry = _entries[uid];
    if (entry == null) return null;
    return (
      uid: uid,
      kind: entry.source.kind,
      name: entry.source.name,
      needsLogin: isNeedsLogin(uid),
    );
  }

  String nameOf(String uid) => _entries[uid]?.source.name ?? '';

  /// Returns a cached authenticated [StorageProvider] for [uid], or null if
  /// the account is not live, needs login, or has unusable credentials.
  StorageProvider? providerFor(String uid) {
    if (_closed) return null;
    final entry = _entries[uid];
    if (entry == null || isNeedsLogin(uid)) return null;
    final existing = entry.provider;
    if (existing != null) return existing;
    final user = entry.source.account;
    if (user == null) return null;
    try {
      final created = _factory(
        entry.source.kind,
        cloudAddressOf(entry.source, entry.mount),
        user,
        storedAuth: cloudAuth(entry.source.configJson),
      );
      return entry.provider = created;
    } on Object catch (e) {
      _log.warning('cloud provider build failed (${e.runtimeType})');
      return null;
    }
  }

  /// Returns the cached [SubsonicClient] for [uid], or null when unavailable.
  SubsonicClient? subsonicClientFor(String uid) {
    final provider = providerFor(uid);
    return provider is SubsonicProvider ? provider.client : null;
  }

  void reportAuthFailed(String uid) {
    final entry = _entries[uid];
    if (entry != null) entry.provider = null;
    onAuthFailed(uid);
  }

  void _onRows(List<TypedResult> rows) {
    if (_closed) return;
    final next = <String, _Entry>{};
    final dropped = <String>[];
    for (final row in rows) {
      final source = row.readTable(_db.sources);
      final mount = row.readTable(_db.sourceMounts);
      final key = (
        source.kind,
        mount.root ?? source.root ?? '',
        source.account ?? '',
        source.configJson,
      );
      final prev = _entries[source.uid];
      final entry = _Entry(source: source, mount: mount, connectionKey: key);
      if (prev != null && prev.connectionKey == key) {
        entry.provider = prev.provider;
      } else if (prev != null) {
        dropped.add(source.uid);
      }
      next[source.uid] = entry;
    }
    for (final uid in _entries.keys) {
      if (!next.containsKey(uid)) dropped.add(uid);
    }
    _entries
      ..clear()
      ..addAll(next);
    if (!_ready.isCompleted) _ready.complete();
    for (final uid in dropped) {
      for (final listener in _dropListeners.toList()) {
        listener(uid);
      }
    }
  }

  void _onError(Object e) {
    _log.warning('cloud account watch failed (${e.runtimeType})');
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _sub?.cancel();
    _sub = null;
    _entries.clear();
    _dropListeners.clear();
    if (!_ready.isCompleted) _ready.complete();
  }
}
