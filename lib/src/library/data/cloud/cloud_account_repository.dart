import 'dart:async' show unawaited;

import 'package:drift/drift.dart';

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../database/database.dart';
import '../../../database/remote_library_folders.dart';
import 'cloud_accounts_query.dart';
import 'cloud_connections.dart';
import 'cloud_credentials.dart';

abstract interface class AccountEvents {
  Future<void> select(String kind, String uid);
  Future<void> touch(String uid);
  Future<void> prune(Set<String> live);
}

abstract interface class AccountSync {
  Future<T> exclusive<T>(String uid, Future<T> Function() change);
  void clearAuthFailed(String uid);
  void requestFull(String uid, {Set<String>? keys});
}

class AccountPrefill {
  const AccountPrefill(this.kind, this.address, this.username, [this.password]);
  final String kind, address;
  final String? username, password;
}

sealed class AccountResult {}

class Added extends AccountResult {
  Added(this.uid);
  final String uid;
}

class AlreadyAdded extends AccountResult {
  AlreadyAdded(this.uid);
  final String uid;
}

class Edited extends AccountResult {}

class DuplicateOf extends AccountResult {
  DuplicateOf(this.uid);
  final String uid;
}

class DifferentRoot extends AccountResult {
  DifferentRoot(this.prefill);
  final AccountPrefill prefill;
}

class NeedsFolderDecision extends AccountResult {
  NeedsFolderDecision(this.outsideKeys);
  final Set<String> outsideKeys;
}

class NeedsPassword extends AccountResult {}

class CloudAccountRepository {
  CloudAccountRepository(
    this.db,
    this.connections,
    this.sync,
    this.events, {
    this.defaultCancel,
    this.wrapCheck,
  }) : accounts = CloudAccountsQuery(db);
  final AppDatabase db;
  final CloudConnections connections;

  /// Guards the provider of an add or edit check.
  final StorageProvider Function(StorageProvider)? wrapCheck;
  final AccountSync sync;
  final AccountEvents events;
  final CancelToken? defaultCancel;
  final CloudAccountsQuery accounts;
  int get _now => DateTime.now().millisecondsSinceEpoch;

  void _checkCancel(CancelToken? cancel) {
    if (cancel?.isCancelled == true) {
      throw const SourceError(SourceErrorKind.cancelled);
    }
  }

  /// Opens a provider only to check a login. The caller gives it back.
  StorageProvider _openCheck(
    String kind,
    String root,
    String? user, {
    String? password,
    Map<String, Object?>? storedAuth,
    CancelToken? cancel,
  }) {
    _checkCancel(cancel);
    return connections.openCheck(
      kind,
      root: root,
      user: user,
      password: password,
      storedAuth: storedAuth,
    );
  }

  String _normalized(CloudSource source, String input) =>
      switch (source.normalizeRoot(input)) {
        Ok(:final value) => value,
        Err(:final error) => throw ArgumentError(error.name),
      };

  bool _scans(String kind) =>
      connections.sourceOf(kind)?.traits.scansIntoLibrary ?? false;

  Future<ConnectionResult> _connect(
    StorageProvider provider,
    CancelToken? cancel,
  ) async => switch (await provider.connect(cancel: cancel ?? CancelToken())) {
    Err(:final error) => throw error,
    Ok(:final value) => value,
  };

  /// Address and password would put the login of such a source in the
  /// database.
  void _refuseKeyring(CloudSource source) {
    if (source.traits.loginInKeyring) {
      throw StateError('This source signs in itself');
    }
  }

  Future<AccountResult> add(
    String kind,
    String address,
    String? username,
    String password,
    String displayName, {
    CancelToken? cancel,
    void Function()? onCommit,
  }) async {
    final token = cancel ?? defaultCancel;
    _checkCancel(token);
    final source = connections.usable(kind);
    _refuseKeyring(source);
    final url = _normalized(source, address);
    final checked = _openCheck(
      kind,
      url,
      username,
      password: password,
      cancel: token,
    );
    final ConnectionResult checkedResult;
    try {
      checkedResult = await _connect(
        wrapCheck?.call(checked) ?? checked,
        token,
      );
    } finally {
      unawaited(connections.giveBack(checked));
    }
    _checkCancel(token);
    final auth = checkedResult.auth;
    final account = checkedResult.account ?? username;
    final root = checkedResult.root ?? url;
    final result = await db.transaction<AccountResult>(() async {
      _checkCancel(token);
      final identity = await remoteSourceIdentity(db, kind, account, root);
      final now = _now;
      final id = identity.sourceId;
      if (id != null) {
        final old = (await accounts.find(identity.uid))!.source;
        if (old.deletedAt == null) return AlreadyAdded(old.uid);
        _checkCancel(token);
        onCommit?.call();
        await reviveSource(
          db,
          id,
          now,
          name: displayName,
          account: account,
          configJson: cloudConfig(old.configJson, auth),
          credentialRef: null,
          scansIntoLibrary: source.traits.scansIntoLibrary,
        );
      } else {
        _checkCancel(token);
        onCommit?.call();
        final inserted = await db
            .into(db.sources)
            .insert(
              SourcesCompanion.insert(
                uid: identity.uid,
                kind: kind,
                name: displayName,
                account: Value(account),
                root: Value(root),
                configJson: Value(cloudConfig('{}', auth)),
                addedAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.sourceMounts)
            .insert(
              SourceMountsCompanion.insert(
                sourceId: Value(inserted),
                enabled: const Value(true),
                addedAt: now,
              ),
            );
      }
      return Added(identity.uid);
    });
    if (result case Added(:final uid)) {
      sync.clearAuthFailed(uid);
      await events.select(kind, uid);
      if (source.traits.scansIntoLibrary) await _scanFolders(uid);
    }
    return result;
  }

  Future<void> _scanFolders(String uid) async {
    final row = await accounts.live(uid);
    if ((await liveRemoteLibraryFolders(db, row.source.id)).isNotEmpty) {
      sync.requestFull(uid);
    }
  }

  Future<AccountPrefill?> reAddPrefill(String uid) async {
    final row = await accounts.find(uid);
    if (row == null || row.source.deletedAt == null) return null;
    final source = connections.sourceOf(row.source.kind);
    if (source == null) return null;
    return AccountPrefill(
      row.source.kind,
      _normalized(source, row.source.root ?? ''),
      row.source.account,
    );
  }

  Future<void> remove(String uid) async {
    Future<void> change() => sync.exclusive(
      uid,
      () => db.transaction(() async {
        final src = (await accounts.live(uid)).source;
        await removeSource(db, src.id, _now);
        await (db.update(db.sources)..where((s) => s.id.equals(src.id))).write(
          SourcesCompanion(
            configJson: Value(cloudConfig(src.configJson, null)),
            credentialRef: const Value(null),
          ),
        );
      }),
    );
    // The vault works also when this build has no source of the kind.
    final vault = connections.vault?.call();
    await (vault == null ? change() : vault.remove(uid, change));
    await events.prune(
      (await accounts.watch().first).map((a) => a.uid).toSet(),
    );
  }

  Future<bool> _found(
    RemoteScanProvider provider,
    List<String> samples, {
    CancelToken? cancel,
  }) async {
    for (final locator in samples) {
      _checkCancel(cancel);
      switch (await provider.probe(locator, cancel: cancel ?? CancelToken())) {
        case Ok():
          return true;
        case Err(:final error):
          if (error.kind != SourceErrorKind.notFound) throw error;
      }
    }
    return false;
  }

  Future<AccountResult> edit(
    String uid, {
    String? address,
    String? username,
    String? password,
    String? displayName,
    Set<String>? dropFolderKeys,
    CancelToken? cancel,
    void Function()? onCommit,
  }) async {
    final token = cancel ?? defaultCancel;
    _checkCancel(token);
    final row = await accounts.live(uid);
    final src = row.source;
    final source = connections.source(src.kind);
    final old = _normalized(source, src.root ?? '');
    final url = _normalized(source, address ?? old);
    final user = username ?? src.account;
    final keep = password == null || password.isEmpty;
    if (old == url && user == src.account && keep) {
      _checkCancel(token);
      onCommit?.call();
      if (displayName != null) {
        await (db.update(db.sources)..where((s) => s.id.equals(src.id))).write(
          SourcesCompanion(name: Value(displayName), updatedAt: Value(_now)),
        );
      }
      await events.touch(uid);
      return Edited();
    }
    _refuseKeyring(source);
    if (keep && !source.sameServer(old, url)) {
      return NeedsPassword();
    }
    // Known once the check has run.
    String? account = user;
    var root = url;
    Future<DuplicateOf?> duplicate() async {
      final match = await remoteSourceIdentity(db, src.kind, account, root);
      if (match.sourceId != null &&
          match.uid != uid &&
          (await accounts.find(match.uid))?.source.deletedAt == null) {
        return DuplicateOf(match.uid);
      }
      return null;
    }

    connections.usable(src.kind);
    final checked = _openCheck(
      src.kind,
      url,
      user,
      password: keep ? null : password,
      storedAuth: keep ? cloudAuth(src.configJson) : null,
      cancel: token,
    );
    final Map<String, Object?> auth;
    var rebase = false;
    try {
      final provider = wrapCheck?.call(checked) ?? checked;
      final checkedResult = await _connect(provider, token);
      auth = checkedResult.auth;
      account = checkedResult.account ?? user;
      root = checkedResult.root ?? url;
      _checkCancel(token);
      if (await duplicate() case final DuplicateOf match) return match;
      _checkCancel(token);
      if (source.traits.scansIntoLibrary && root != old) {
        final keys = (await liveRemoteLibraryFolders(
          db,
          src.id,
        )).map((f) => f.folderKey).toList();
        final tracks = await db
            .customSelect(
              "SELECT locator FROM tracks WHERE source_id=? AND locator NOT GLOB '../*' ORDER BY status='present' DESC,id LIMIT 5",
              variables: [Variable(src.id)],
            )
            .map((r) => r.read<String>('locator'))
            .get();
        final samples = tracks.isEmpty ? keys.take(5).toList() : tracks;
        if (samples.isNotEmpty &&
            !await _found(
              provider as RemoteScanProvider,
              samples,
              cancel: token,
            )) {
          _checkCancel(token);
          final Set<String> outside;
          try {
            outside = outsideKeys(old, root, keys);
          } on ArgumentError {
            return DifferentRoot(
              AccountPrefill(
                src.kind,
                root,
                account,
                webDavPrefillPassword(auth),
              ),
            );
          }
          if (!(dropFolderKeys ?? const <String>{}).containsAll(outside)) {
            return NeedsFolderDecision(outside);
          }
          rebase = true;
        }
      }
    } finally {
      unawaited(connections.giveBack(checked));
    }
    _checkCancel(token);
    final result = await sync.exclusive(uid, () {
      _checkCancel(token);
      return db.transaction<AccountResult>(() async {
        _checkCancel(token);
        if (await duplicate() case final DuplicateOf match) return match;
        if ((await accounts.live(uid)).source != src) {
          throw StateError('Account changed during edit');
        }
        _checkCancel(token);
        onCommit?.call();
        final now = _now;
        if (rebase) {
          await rebaseSourcePaths(
            db,
            src.id,
            old,
            root,
            dropFolderKeys ?? {},
            now,
          );
        }
        await (db.update(db.sources)..where((s) => s.id.equals(src.id))).write(
          SourcesCompanion(
            root: Value(root),
            account: Value(account),
            name: Value(displayName ?? src.name),
            configJson: Value(cloudConfig(src.configJson, auth)),
            updatedAt: Value(now),
          ),
        );
        await (db.delete(
          db.remoteScanNodes,
        )..where((n) => n.sourceId.equals(src.id))).go();
        await (db.update(
          db.sourceMounts,
        )..where((m) => m.sourceId.equals(src.id))).write(
          const SourceMountsCompanion(
            scanCursor: Value(null),
            lastScanAt: Value(null),
          ),
        );
        return Edited();
      });
    });
    if (result is Edited) {
      sync.clearAuthFailed(uid);
      await events.touch(uid);
      if (source.traits.scansIntoLibrary) await _scanFolders(uid);
    }
    return result;
  }

  Future<int> _libraryId(String uid) async {
    final src = (await accounts.live(uid)).source;
    if (!_scans(src.kind)) {
      throw StateError('Account has no library folders');
    }
    return src.id;
  }

  Stream<List<RemoteLibraryFolder>> libraryFolders(String uid) async* {
    final id = await _libraryId(uid);
    yield* (db.select(db.remoteLibraryFolders)
          ..where((f) => f.sourceId.equals(id) & f.deletedAt.isNull())
          ..orderBy([(f) => OrderingTerm.asc(f.folderKey)]))
        .watch();
  }

  Future<AddFolderResult> addLibraryFolder(String uid, String key) async {
    final id = await _libraryId(uid);
    final result = await sync.exclusive(
      uid,
      () => addRemoteLibraryFolder(db, id, key, key, _now),
    );
    if (result is FolderAdded) sync.requestFull(uid, keys: {key});
    return result;
  }

  Future<void> removeLibraryFolder(String uid, String key) async {
    final id = await _libraryId(uid);
    await sync.exclusive(
      uid,
      () => removeRemoteLibraryFolder(db, id, key, _now),
    );
  }

  Future<bool> undoAdd(String uid, FolderReceipt receipt) async {
    final id = await _libraryId(uid);
    final restored = await sync.exclusive(
      uid,
      () => revertAdd(db, id, receipt, _now),
    );
    if (restored && receipt.absorbedChildKeys.isNotEmpty) {
      sync.requestFull(uid, keys: receipt.absorbedChildKeys.toSet());
    }
    return restored;
  }
}
