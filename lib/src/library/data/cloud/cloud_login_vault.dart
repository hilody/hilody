import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../foundation/async/serial_chain.dart';
import '../../../platform/domain/secret_store.dart';
import '../../../platform/domain/settings_store.dart';

final _log = Logger('cloud.login');

const _prefix = 'hilody.cloud.';

/// Names of keyring entries that may have no account. No secrets.
const cloudLoginWaitingKey = 'library.cloud_login_waiting';

const _closed = SourceError(
  SourceErrorKind.unreachable,
  loginStoreUnavailable: true,
);

/// The logins of the accounts of `loginInKeyring` sources. Each sign-in gets a
/// new entry, `hilody.cloud.<uid>.<random>`, named by `sources.credential_ref`.
///
/// A name is written to the waiting list before its entry is stored or deleted,
/// so a killed app leaves nothing that [cleanUp] cannot find. Entries are never
/// found by listing the keyring: other installs of the same user share it.
///
/// Every change holds the lock of its account. A caller takes it before any
/// lock of its own (`AccountSync.exclusive`), never after.
class CloudLoginVault {
  CloudLoginVault(
    this._db,
    this._secrets,
    this._settings, {
    this.limit = const Duration(seconds: 3),
  });

  final AppDatabase _db;
  final SecretStore _secrets;
  final SettingsStore _settings;

  /// For one keyring call.
  final Duration limit;

  final _calls = SerialChain();
  final _locks = <String, SerialChain>{};

  /// Names whose write was given up on. It may still land, so they stay on the
  /// waiting list until the next start.
  final _unsure = <String>{};

  /// The stored login of [account], revoked once the row names another entry.
  StoredLogin loginOf(Source account) =>
      _Login(this, account.uid, account.credentialRef);

  /// Stores [auth] under a new name, lets [commit] write that name to the row
  /// and deletes the entry it replaces. [commit] throws only when it wrote
  /// nothing. Answers false, having stored nothing, when [wanted] refuses the
  /// row as it is under the lock.
  Future<bool> replace(
    String uid,
    Map<String, Object?> auth,
    Future<void> Function(String credentialRef) commit, {
    FutureOr<bool> Function(Source? row)? wanted,
  }) => _locked(uid, () async {
    final row = await _row(uid);
    if (wanted != null && !await wanted(row)) return false;
    final name = _newName(uid);
    final names = [name, ?row?.credentialRef];
    await _remember(names);
    try {
      await _write(name, auth);
      await commit(name);
    } finally {
      await _settle(uid, names);
    }
    return true;
  });

  /// Whether the keyring takes a new entry, asked before the user types
  /// anything. Stores an empty one under its own name and deletes it; one that
  /// stays behind is on the waiting list, so [cleanUp] takes it.
  Future<bool> works() {
    // No account has this uid.
    const uid = 'check';
    return _locked(uid, () async {
      final name = _newName(uid);
      await _remember([name]);
      try {
        await _write(name, const {});
        return true;
      } on SourceError {
        return false;
      } finally {
        await _settle(uid, [name]);
      }
    });
  }

  /// [commit] removes the account and clears its `credential_ref`.
  Future<void> remove(String uid, Future<void> Function() commit) =>
      _locked(uid, () async {
        final name = (await _row(uid))?.credentialRef;
        if (name == null) return commit();
        await _remember([name]);
        try {
          await commit();
        } finally {
          await _settle(uid, [name]);
        }
      });

  /// Finishes what a killed app or a closed keyring left, and what an older
  /// app version removed. Run when the app starts. Never throws.
  Future<void> cleanUp() async {
    try {
      final removed =
          await (_db.select(_db.sources)..where(
                (s) => s.deletedAt.isNotNull() & s.credentialRef.isNotNull(),
              ))
              .get();
      final names = <String, Set<String>>{};
      for (final name in _waiting) {
        final end = name.lastIndexOf('.');
        if (!name.startsWith(_prefix) || end <= _prefix.length) continue;
        (names[name.substring(_prefix.length, end)] ??= {}).add(name);
      }
      for (final row in removed) {
        final name = row.credentialRef!;
        if (name.startsWith(_prefix)) (names[row.uid] ??= {}).add(name);
      }
      for (final MapEntry(:key, :value) in names.entries) {
        await _locked(key, () => _settle(key, value));
      }
    } on Object catch (e) {
      _log.warning('login cleanup failed (${e.runtimeType})');
    }
  }

  /// Deletes the entries of [names] that no live account names and takes the
  /// settled ones off the waiting list. Call under the lock. Never throws.
  Future<void> _settle(String uid, Iterable<String> names) async {
    try {
      final row = await _row(uid);
      final live = row?.deletedAt == null ? row?.credentialRef : null;
      for (final name in names) {
        if (name != live) {
          try {
            await _call(() => _secrets.delete(name));
          } on SourceError {
            continue;
          }
          await (_db.update(_db.sources)..where(
                (s) =>
                    s.uid.equals(uid) &
                    s.deletedAt.isNotNull() &
                    s.credentialRef.equals(name),
              ))
              .write(const SourcesCompanion(credentialRef: Value(null)));
          if (_unsure.contains(name)) continue;
        }
        await _store(_waiting..remove(name));
      }
    } on Object catch (e) {
      _log.warning('login cleanup failed (${e.runtimeType})');
    }
  }

  String _newName(String uid) {
    final random = Random.secure();
    return '$_prefix$uid.'
        '${List.generate(16, (_) => random.nextInt(16).toRadixString(16)).join()}';
  }

  Future<T> _locked<T>(String uid, Future<T> Function() body) =>
      _locks.putIfAbsent(uid, SerialChain.new).run(body);

  Future<Source?> _row(String uid) => (_db.select(
    _db.sources,
  )..where((s) => s.uid.equals(uid))).getSingleOrNull();

  Set<String> get _waiting => switch (_settings.read(cloudLoginWaitingKey)) {
    final List<Object?> names => names.whereType<String>().toSet(),
    _ => {},
  };

  Future<void> _store(Set<String> names) => _settings.write(
    cloudLoginWaitingKey,
    names.isEmpty ? null : names.toList(),
  );

  Future<void> _remember(Iterable<String> names) async {
    await _store(_waiting..addAll(names));
    await _settings.flush();
  }

  Future<void> _write(String name, Map<String, Object?> auth) => _call(
    () => _secrets.write(name, jsonEncode(auth)),
    onGivenUp: () => _unsure.add(name),
  );

  /// One keyring call at a time, each given up after [limit]. A call that was
  /// given up on may still happen.
  Future<T> _call<T>(Future<T> Function() call, {void Function()? onGivenUp}) =>
      _calls.run(() async {
        try {
          return await call().timeout(limit);
        } on Object catch (e) {
          if (e is TimeoutException) onGivenUp?.call();
          // The message may hold the entry: only the type is logged.
          _log.warning('keyring call failed (${e.runtimeType})');
          throw _closed;
        }
      });
}

class _Login implements StoredLogin {
  _Login(this._vault, this._uid, this._name);
  final CloudLoginVault _vault;
  final String _uid;
  final String? _name;

  @override
  Future<Map<String, Object?>?> read() async {
    final name = _name;
    if (name == null) return null;
    final text = await _vault._call(() => _vault._secrets.read(name));
    if (text == null) {
      // Null would send an account that has just signed in again back to the
      // sign-in page.
      if (await _isRevoked(name)) {
        throw const SourceError(SourceErrorKind.cancelled);
      }
      return null;
    }
    try {
      final value = jsonDecode(text);
      return value is Map<String, Object?> ? value : null;
    } on FormatException {
      // Its message quotes the entry.
      return null;
    }
  }

  @override
  Future<void> write(Map<String, Object?> auth) async {
    final name = _name;
    if (name == null) return;
    await _vault._locked(_uid, () async {
      if (await _isRevoked(name)) return;
      await _vault._write(name, auth);
    });
  }

  Future<bool> _isRevoked(String name) async {
    final row = await _vault._row(_uid);
    return row == null || row.deletedAt != null || row.credentialRef != name;
  }

  @override
  String toString() => 'StoredLogin';
}
