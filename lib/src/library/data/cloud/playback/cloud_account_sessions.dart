import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../../database/database.dart';
import '../../../../extension/domain/cloud_source_block.dart';
import '../cloud_connections.dart';

final _log = Logger('cloud.sessions');

/// Snapshot of a live cloud account's playback readiness.
typedef CloudLiveAccount = ({
  String uid,
  String kind,
  String name,
  bool needsLogin,
});

enum CloudProviderFailure {
  /// The account list has not been read yet, or the sessions are closed.
  notReady,

  /// No live account with this uid.
  removed,

  /// The login was refused, or there are no stored credentials.
  needsLogin,

  /// This build has no source of this kind.
  notRegistered,

  /// The source breaks its own contract.
  misconfigured,

  /// Anything else while building the provider.
  failed,
}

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
    this._connections, {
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
          _db.sources.kind.isNotIn([SourceKind.local, SourceKind.plugin]) &
              _db.sources.deletedAt.isNull(),
        );
    _sub = query.watch().listen(_onRows, onError: _onError);
  }

  final AppDatabase _db;
  final CloudConnections _connections;
  final bool Function(String uid) isNeedsLogin;
  final void Function(String uid) onAuthFailed;

  final _entries = <String, _Entry>{};
  final _dropListeners = <void Function(String uid)>{};
  final _ready = Completer<void>();
  StreamSubscription<List<TypedResult>>? _sub;
  bool _closed = false;
  bool _listed = false;

  /// The accounts in the database; null until it was really read, so nothing
  /// is deleted for an account that is only not known yet.
  Set<String>? get liveUids =>
      _listed && !_closed ? _entries.keys.toSet() : null;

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

  /// What the source of [uid] can do; null when the account is not live or
  /// this build has no such source.
  CloudSourceTraits? traitsOf(String uid) {
    final kind = _entries[uid]?.source.kind;
    return kind == null ? null : _connections.sourceOf(kind)?.traits;
  }

  String nameOf(String uid) => _entries[uid]?.source.name ?? '';

  /// Whose songs the account [uid] reads: its kind, address and user name,
  /// never the password. Null when there is no such account.
  String? ownerOf(String uid) {
    final entry = _entries[uid];
    if (entry == null) return null;
    return jsonEncode([
      entry.source.kind,
      entry.mount.root ?? entry.source.root ?? '',
      entry.source.account ?? '',
    ]);
  }

  /// Returns the cached authenticated [StorageProvider] for [uid], opening it
  /// when needed, or why there is none. Never asks for the licence: a song
  /// that is playing plays to its end.
  Result<StorageProvider, CloudProviderFailure> providerFor(String uid) {
    if (_closed || !isReady) return const Err(CloudProviderFailure.notReady);
    final entry = _entries[uid];
    if (entry == null) return const Err(CloudProviderFailure.removed);
    if (isNeedsLogin(uid)) return const Err(CloudProviderFailure.needsLogin);
    final existing = entry.provider;
    if (existing != null) return Ok(existing);
    try {
      return Ok(entry.provider = _connections.openAccount(entry.source));
    } on CloudSourceBlocked {
      return const Err(CloudProviderFailure.notRegistered);
    } on CloudSourceMisconfigured catch (e) {
      _log.warning('cloud provider build failed (${e.runtimeType})');
      return const Err(CloudProviderFailure.misconfigured);
    } on Object catch (e) {
      _log.warning('cloud provider build failed (${e.runtimeType})');
      return Err(
        e is SourceError && e.kind == SourceErrorKind.authFailed
            ? CloudProviderFailure.needsLogin
            : CloudProviderFailure.failed,
      );
    }
  }

  /// Keeps one of [providerFor] open until the answered call, also when the
  /// session drops it meanwhile: see [CloudConnections.borrow].
  void Function() borrow(StorageProvider provider) =>
      _connections.borrow(provider);

  void _giveBack(StorageProvider? provider) {
    if (provider != null) unawaited(_connections.giveBack(provider));
  }

  void reportAuthFailed(String uid) {
    final entry = _entries[uid];
    final provider = entry?.provider;
    entry?.provider = null;
    onAuthFailed(uid);
    _giveBack(provider);
  }

  void _onRows(List<TypedResult> rows) {
    if (_closed) return;
    final next = <String, _Entry>{};
    final dropped = <String>[];
    final stale = <StorageProvider?>[];
    for (final row in rows) {
      final source = row.readTable(_db.sources);
      final mount = row.readTable(_db.sourceMounts);
      final key = (
        source.kind,
        mount.root ?? source.root ?? '',
        source.account ?? '',
        source.configJson,
        source.credentialRef,
      );
      final prev = _entries[source.uid];
      final entry = _Entry(source: source, mount: mount, connectionKey: key);
      if (prev != null && prev.connectionKey == key) {
        entry.provider = prev.provider;
      } else if (prev != null) {
        dropped.add(source.uid);
        stale.add(prev.provider);
      }
      next[source.uid] = entry;
    }
    for (final uid in _entries.keys) {
      if (next.containsKey(uid)) continue;
      dropped.add(uid);
      stale.add(_entries[uid]!.provider);
    }
    _entries
      ..clear()
      ..addAll(next);
    _listed = true;
    if (!_ready.isCompleted) _ready.complete();
    for (final uid in dropped) {
      for (final listener in _dropListeners.toList()) {
        listener(uid);
      }
    }
    stale.forEach(_giveBack);
  }

  void _onError(Object e) {
    _log.warning('cloud account watch failed (${e.runtimeType})');
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _sub?.cancel();
    _sub = null;
    for (final entry in _entries.values) {
      _giveBack(entry.provider);
    }
    _entries.clear();
    _dropListeners.clear();
    if (!_ready.isCompleted) _ready.complete();
  }
}
