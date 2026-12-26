import 'dart:async';

import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../extension/domain/cloud_source_block.dart';
import '../../../foundation/async/serial_chain.dart';
import 'cloud_credentials.dart';
import 'cloud_login_vault.dart';

final _log = Logger('cloud.connections');

/// The provider does not do what the traits of its source say: a mistake in
/// the source, not in the server or the login.
final class CloudSourceMisconfigured implements Exception {
  const CloudSourceMisconfigured(this.kind);
  final String kind;
  @override
  String toString() => 'CloudSourceMisconfigured($kind)';
}

/// Borrows a provider and answers the call that returns it.
typedef CloudBorrow = void Function() Function(StorageProvider provider);

class _Open {
  int borrowers = 0;
  bool givenBack = false;
  bool closing = false;
  final closed = Completer<void>();
}

/// Opens every cloud provider of the app, counts who is using it and closes it.
/// Whoever opens one gives it back; whoever uses one that another may give
/// back borrows it. Nobody else counts.
final class CloudConnections {
  CloudConnections({
    required this.http,
    required this.sourceOf,
    required this.blockOf,
    this.vault,
  });
  final SourceHttpClient http;
  final CloudSource? Function(String kind) sourceOf;
  final CloudSourceCheck blockOf;

  /// The logins of `loginInKeyring` sources. A call, so that the keyring and
  /// its settings are only asked for when an account needs them.
  final CloudLoginVault Function()? vault;

  /// The sessions handed to the account repository in this run, by content:
  /// the account and entry that took one, or null once it was not kept and is
  /// being signed out. Memory only: it holds secrets.
  final handedIn = <String, ({String uid, String ref})?>{};

  /// Stored logins, by entry name, that a removal has asked the server to end.
  /// Such a login may be dead even when the account is still here.
  final ending = <String>{};

  /// One hand-in of a session at a time, so it never has two checks.
  final handInTurns = <String, SerialChain>{};

  final _open = Map<StorageProvider, _Open>.identity();

  /// Kept after the give back: the app may ask for the browse adapter then.
  final _openedBy = Expando<({CloudSource source, String? uid})>();

  /// Throws [CloudSourceBlocked] (`notRegistered`).
  CloudSource source(String kind) =>
      sourceOf(kind) ??
      (throw CloudSourceBlocked(kind, CloudSourceBlock.notRegistered));

  /// Like [source], and also throws while the kind is locked. For work that
  /// starts something new (add, edit, browse), not for a song that is playing.
  CloudSource usable(String kind) {
    if (blockOf(kind) case final block?) throw CloudSourceBlocked(kind, block);
    return source(kind);
  }

  /// Opens a stored account.
  StorageProvider openAccount(Source account) {
    final root = account.root;
    if (root == null) throw StateError('Invalid cloud mount');
    final kind = source(account.kind);
    final keyring = kind.traits.loginInKeyring;
    return _track(
      kind,
      CloudOpenRequest(
        http: http,
        root: root,
        user: account.account,
        accountUid: account.uid,
        storedAuth: keyring ? null : cloudAuth(account.configJson),
        login: keyring ? vault?.call().loginOf(account) : null,
        loginGeneration: keyring ? account.credentialRef : null,
      ),
    );
  }

  /// Opens only to check a login: there is no account uid.
  StorageProvider openCheck(
    String kind, {
    required String root,
    String? user,
    String? password,
    Map<String, Object?>? storedAuth,
  }) => _track(
    source(kind),
    CloudOpenRequest(
      http: http,
      root: root,
      user: user,
      password: password,
      storedAuth: storedAuth,
    ),
  );

  StorageProvider _track(CloudSource source, CloudOpenRequest request) {
    final provider = source.open(request);
    _open[provider] = _Open();
    _openedBy[provider] = (source: source, uid: request.accountUid);
    if (source.traits.scansIntoLibrary != (provider is RemoteScanProvider) ||
        source.traits.refreshesSongs != (provider is SongRefreshProvider)) {
      // Closing is best effort; the mistake is reported now.
      giveBack(provider).ignore();
      throw CloudSourceMisconfigured(source.kind);
    }
    return provider;
  }

  /// The browse adapter of a provider opened by [openAccount], else null.
  Object? browse(StorageProvider provider) {
    final opened = _openedBy[provider];
    final uid = opened?.uid;
    return uid == null ? null : opened!.source.browse(provider, uid);
  }

  /// Keeps [provider] open until the answered call, even if it is given back
  /// meanwhile. Throws a `cancelled` [SourceError] once it was given back. A
  /// provider that was not opened here is not counted.
  void Function() borrow(StorageProvider provider) {
    final open = _open[provider];
    if (open == null ? _openedBy[provider] != null : open.givenBack) {
      throw const SourceError(SourceErrorKind.cancelled);
    }
    if (open == null) return () {};
    open.borrowers++;
    var ended = false;
    return () {
      if (ended) return;
      ended = true;
      if (--open.borrowers == 0 && open.givenBack) _close(provider, open);
    };
  }

  /// Borrows [provider] while [body] runs.
  Future<T> use<T>(StorageProvider provider, Future<T> Function() body) async {
    final end = borrow(provider);
    try {
      return await body();
    } finally {
      end();
    }
  }

  /// Gives [provider] back: it is closed, when it is a [ClosableProvider], as
  /// soon as nobody borrows it, and the answer completes then. A second call
  /// does nothing more. Never throws.
  Future<void> giveBack(StorageProvider provider) {
    final open = _open[provider];
    if (open == null) return Future.value();
    if (provider is! ClosableProvider) {
      _open.remove(provider);
      return Future.value();
    }
    open.givenBack = true;
    if (open.borrowers == 0) _close(provider, open);
    return open.closed.future;
  }

  Future<void> _close(StorageProvider provider, _Open open) async {
    if (open.closing) return;
    open.closing = true;
    try {
      await (provider as ClosableProvider).close();
    } on Object catch (e) {
      _log.warning('cloud provider close failed (${e.runtimeType})');
    } finally {
      _open.remove(provider);
      open.closed.complete();
    }
  }

  /// Gives back everything that is still open. A borrower that has not ended
  /// after [limit] loses its provider, so that the app can exit: all the hooks
  /// before an exit share one second.
  Future<void> closeAll({
    Duration limit = const Duration(milliseconds: 500),
  }) async {
    final all = Map.of(_open);
    final closed = Future.wait([for (final p in all.keys) giveBack(p)]);
    if (all.values.every((open) => open.borrowers == 0)) {
      await closed;
      return;
    }
    await closed.timeout(
      limit,
      onTimeout: () {
        for (final MapEntry(:key, :value) in all.entries) {
          if (_open.containsKey(key)) _close(key, value);
        }
        return closed;
      },
    );
  }
}
