import 'dart:async' show unawaited;
import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart' show sessionMayRemain;
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../database/remote_library_folders.dart';
import '../../../foundation/async/serial_chain.dart';
import 'cloud_accounts_query.dart';
import 'cloud_connections.dart';
import 'cloud_credentials.dart';
import 'cloud_login_vault.dart';

final _log = Logger('cloud.accounts');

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
    this.limit = const Duration(seconds: 5),
    this.isOffline,
    this.needsLogin,
  }) : accounts = CloudAccountsQuery(db);
  final AppDatabase db;
  final CloudConnections connections;

  /// Guards the provider of an add or edit check.
  final StorageProvider Function(StorageProvider)? wrapCheck;
  final AccountSync sync;
  final AccountEvents events;
  final CancelToken? defaultCancel;

  /// For the close of a login check and for a sign out.
  final Duration limit;
  final bool Function()? isOffline;

  /// Whether the app has been told that the account must sign in again.
  final bool Function(String uid)? needsLogin;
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
      Source? old;
      if (identity.sourceId != null) {
        old = (await accounts.find(identity.uid))!.source;
        if (old.deletedAt == null) return AlreadyAdded(old.uid);
      }
      _checkCancel(token);
      onCommit?.call();
      await _insertOrRevive(
        source,
        old,
        uid: identity.uid,
        name: displayName,
        account: account,
        root: root,
        auth: auth,
      );
      return Added(identity.uid);
    });
    if (result case Added(:final uid)) {
      sync.clearAuthFailed(uid);
      await events.select(kind, uid);
      if (source.traits.scansIntoLibrary) await _scanFolders(uid);
    }
    return result;
  }

  /// A new row, or the removed one [old] brought back. Call in a transaction.
  Future<void> _insertOrRevive(
    CloudSource source,
    Source? old, {
    required String uid,
    required String name,
    required String? account,
    required String root,
    Map<String, Object?>? auth,
    String? credentialRef,
  }) async {
    final now = _now;
    if (old != null) {
      return reviveSource(
        db,
        old.id,
        now,
        name: name,
        account: account,
        configJson: cloudConfig(old.configJson, auth),
        credentialRef: credentialRef,
        scansIntoLibrary: source.traits.scansIntoLibrary,
      );
    }
    final inserted = await db
        .into(db.sources)
        .insert(
          SourcesCompanion.insert(
            uid: uid,
            kind: source.kind,
            name: name,
            account: Value(account),
            root: Value(root),
            configJson: Value(cloudConfig('{}', auth)),
            credentialRef: Value(credentialRef),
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

  CloudLoginVault get _vault =>
      connections.vault?.call() ?? (throw StateError('No keyring'));

  /// Stores the account of a sign-in that the source of [kind] has just made
  /// itself; [auth] is its new session. The repository owns that session from
  /// here: it is kept, or signed out at the server, whatever the answer or the
  /// error; when that sign out is not sure to have worked, [sessionMayRemain]
  /// holds true for [auth]. [AlreadyAdded] when the account is here and still signed in; the
  /// session it uses is not touched. One that needs a new sign-in takes this
  /// one and answers [Added].
  ///
  /// A session is known by its content, so hand each one in once. One that was
  /// kept is answered without opening it again; one that was not is refused
  /// with `authFailed`. The check has no time limit of its own: the caller
  /// gives it one ([cancel], or `checkingRepository`).
  Future<AccountResult> addSignedIn(
    String kind,
    Map<String, Object?> auth,
    String displayName, {
    CancelToken? cancel,
  }) async => (await _keepSignIn(
    connections.source(kind),
    auth,
    cancel ?? defaultCancel,
    displayName: displayName,
  ))!;

  /// Gives the account [uid] the new session [auth], signed out like the one of
  /// [addSignedIn] when it is not kept. False when the sign-in is of someone
  /// else.
  ///
  /// [uid] must be an account that was added. For any other the kind of source,
  /// and so how to sign [auth] out, is unknown: it throws a [StateError] and the
  /// session stays alive.
  Future<bool> signInAgain(
    String uid,
    Map<String, Object?> auth, {
    CancelToken? cancel,
  }) async {
    final row = await accounts.find(uid);
    if (row == null) {
      sessionMayRemain[auth] = true;
      throw StateError('Unknown cloud account');
    }
    final result = await _keepSignIn(
      connections.source(row.source.kind),
      auth,
      cancel ?? defaultCancel,
      only: uid,
    );
    return result != null;
  }

  /// Whether [row] can still use the login it has. No network.
  Future<bool> _signedIn(Source row) async {
    if (needsLogin?.call(row.uid) ?? false) return false;
    if (connections.ending.contains(row.credentialRef)) return false;
    try {
      return await _vault.loginOf(row).read() != null;
    } on SourceError {
      // A keyring that does not answer must not stand in the way of a new
      // sign-in.
      return false;
    }
  }

  /// With [only], stores the sign-in for that account and no other: null when
  /// it is of someone else.
  Future<AccountResult?> _keepSignIn(
    CloudSource source,
    Map<String, Object?> auth,
    CancelToken? token, {
    String? displayName,
    String? only,
  }) {
    final handIn = jsonEncode([source.kind, auth]);
    return connections.handInTurns.putIfAbsent(handIn, SerialChain.new).run(
      () async {
        if (connections.handedIn.containsKey(handIn)) {
          final kept = connections.handedIn[handIn];
          // It is signed out: opening it again could only fail.
          if (kept == null) {
            throw const SourceError(SourceErrorKind.authFailed);
          }
          final row = (await accounts.find(kept.uid))?.source;
          if (row != null &&
              row.deletedAt == null &&
              row.credentialRef == kept.ref &&
              !connections.ending.contains(kept.ref)) {
            if (only == null) return AlreadyAdded(kept.uid);
            return kept.uid == only ? Added(kept.uid) : null;
          }
        }
        return _storeSignIn(
          source,
          handIn,
          auth,
          token,
          displayName: displayName,
          only: only,
        );
      },
    );
  }

  Future<AccountResult?> _storeSignIn(
    CloudSource source,
    String handIn,
    Map<String, Object?> auth,
    CancelToken? token, {
    String? displayName,
    String? only,
  }) async {
    if (!source.traits.loginInKeyring) {
      throw StateError('This source signs in with address and password');
    }
    var session = auth;
    var kept = false;
    // Whether the sign out that waits for a check ended the session.
    Future<bool>? ending;
    // The request or the close may still run, and one session must not have two
    // connections: sign out once this one has closed.
    void signOutAfter(Future<void> closed, Map<String, Object?> ended) {
      connections.handedIn[handIn] = null;
      ending = closed.then((_) => _signOutSession(source.kind, ended));
    }

    try {
      // In here, so that a refused session is signed out too.
      connections.usable(source.kind);
      final checked = _openCheck(
        source.kind,
        _normalized(source, ''),
        null,
        storedAuth: auth,
        cancel: token,
      );
      final ConnectionResult result;
      try {
        result = await _connect(wrapCheck?.call(checked) ?? checked, token);
      } catch (_) {
        signOutAfter(connections.giveBack(checked), auth);
        rethrow;
      }
      session = result.auth;
      // The real connection uses the same key.
      final closed = connections.giveBack(checked);
      await closed.timeout(
        limit,
        onTimeout: () {
          signOutAfter(closed, session);
          throw const SourceError(SourceErrorKind.timeout);
        },
      );
      _checkCancel(token);
      final account = result.account;
      if (account == null) throw const SourceError(SourceErrorKind.protocol);
      final root = result.root ?? _normalized(source, '');
      final uid = (await remoteSourceIdentity(
        db,
        source.kind,
        account,
        root,
      )).uid;
      if (only != null && uid != only) return null;
      var wasLive = false;
      final stored = await _vault.replace(
        uid,
        session,
        (ref) => sync.exclusive(uid, () async {
          await db.transaction(() async {
            _checkCancel(token);
            final identity = await remoteSourceIdentity(
              db,
              source.kind,
              account,
              root,
            );
            if (identity.uid != uid) {
              throw StateError('Account changed during sign-in');
            }
            final old = identity.sourceId == null
                ? null
                : (await accounts.find(uid))!.source;
            wasLive = old != null && old.deletedAt == null;
            if (wasLive) {
              await (db.update(
                db.sources,
              )..where((s) => s.id.equals(old!.id))).write(
                SourcesCompanion(
                  credentialRef: Value(ref),
                  updatedAt: Value(_now),
                ),
              );
            } else {
              await _insertOrRevive(
                source,
                old,
                uid: uid,
                name: displayName!,
                account: account,
                root: root,
                credentialRef: ref,
              );
            }
          });
          kept = true;
          connections.handedIn[handIn] = (uid: uid, ref: ref);
        }),
        wanted: (row) async {
          _checkCancel(token);
          final live = row != null && row.deletedAt == null;
          if (only != null) {
            if (!live) throw StateError('Unknown cloud account');
            return true;
          }
          return !live || !await _signedIn(row);
        },
      );
      if (!stored) return AlreadyAdded(uid);
      sync.clearAuthFailed(uid);
      if (wasLive) {
        await events.touch(uid);
      } else {
        await events.select(source.kind, uid);
        if (source.traits.scansIntoLibrary) await _scanFolders(uid);
      }
      return Added(uid);
    } finally {
      if (!kept) {
        connections.handedIn[handIn] = null;
        // A check that does not close in time leaves the answer unknown.
        final ended =
            await (ending?.timeout(limit, onTimeout: () => false) ??
                _signOutSession(source.kind, session));
        if (!ended) sessionMayRemain[auth] = true;
      }
    }
  }

  /// Ends a session that is not kept: nothing else ever can. Best effort; false
  /// when it may still be alive.
  Future<bool> _signOutSession(String kind, Map<String, Object?> auth) async {
    try {
      final provider = connections.openCheck(
        kind,
        root: _normalized(connections.source(kind), ''),
        storedAuth: auth,
      );
      return await _signOut(provider);
    } on Object catch (e) {
      _log.warning('cloud sign out failed (${e.runtimeType})');
      return false;
    }
  }

  /// Asks the server to end the session of [provider], then gives it back.
  /// False when the session may still be alive.
  Future<bool> _signOut(StorageProvider provider) async {
    final cancel = CancelToken();
    try {
      if (provider case final SignOutProvider out) {
        // Not borrowed: a sign out that hangs loses its connection.
        return await out.signOut(cancel: cancel).timeout(limit) is Ok;
      }
      return true;
    } on Object catch (e) {
      cancel.cancel();
      _log.warning('cloud sign out failed (${e.runtimeType})');
      return false;
    } finally {
      unawaited(connections.giveBack(provider));
    }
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

  /// Signs out at the server first, then removes whatever the answer is. False
  /// when a session of the account may still be alive there. A sign-in that is
  /// stored meanwhile wins: the account stays and this throws a [StateError].
  /// [onSignOut] gets the same answer before anything is removed.
  Future<bool> remove(
    String uid, {
    void Function(bool ended)? onSignOut,
  }) async {
    final account = (await accounts.live(uid)).source;
    // Before the lock of the vault: the source may store its session meanwhile,
    // and that waits for the lock. Nothing is written yet, so an app killed
    // here leaves a live account that needs a new sign-in.
    final signedOut = await _signOutStored(account);
    onSignOut?.call(signedOut);
    Future<void> change() => sync.exclusive(
      uid,
      () => db.transaction(() async {
        final src = (await accounts.live(uid)).source;
        if (src.credentialRef != account.credentialRef) {
          throw StateError('Account changed during removal');
        }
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
    return signedOut;
  }

  /// Only the sources this build has, and only with a network.
  Future<bool> _signOutStored(Source account) async {
    // Without the source, or a provider, only a keyring session is known of.
    final unknown = account.credentialRef == null;
    if (connections.sourceOf(account.kind) == null) return unknown;
    final StorageProvider provider;
    try {
      provider = connections.openAccount(account);
    } on Object catch (e) {
      _log.warning('cloud sign out failed (${e.runtimeType})');
      return unknown;
    }
    if (provider is SignOutProvider && (isOffline?.call() ?? false)) {
      unawaited(connections.giveBack(provider));
      return false;
    }
    final ref = account.credentialRef;
    if (provider is SignOutProvider && ref != null) connections.ending.add(ref);
    return _signOut(provider);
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

  /// [displayPath] is the folder's name, kept only for a source with
  /// `songsDirectlyInFolder`; any other one builds its tree from the key. A
  /// folder that is already there takes the new name. Without one (null or
  /// blank) such a source keeps the stored name, also of a removed folder, and
  /// a folder that never had a name is refused with a [StateError].
  Future<AddFolderResult> addLibraryFolder(
    String uid,
    String key, {
    String? displayPath,
  }) async {
    final id = await _libraryId(uid);
    final kind = (await accounts.live(uid)).source.kind;
    final named =
        connections.sourceOf(kind)?.traits.songsDirectlyInFolder ?? false;
    final result = await sync.exclusive(uid, () async {
      var path = key;
      if (named) {
        path = displayPath?.trim().isNotEmpty ?? false
            ? displayPath!
            : await libraryFolderName(db, id, key) ?? '';
        if (path.trim().isEmpty) {
          throw StateError('A folder of this source needs a name');
        }
      }
      return addRemoteLibraryFolder(db, id, key, path, _now);
    });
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
