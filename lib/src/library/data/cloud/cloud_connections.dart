import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../extension/domain/cloud_source_block.dart';
import 'cloud_credentials.dart';

final _log = Logger('cloud.connections');

/// The provider does not do what the traits of its source say: a mistake in
/// the source, not in the server or the login.
final class CloudSourceMisconfigured implements Exception {
  const CloudSourceMisconfigured(this.kind);
  final String kind;
  @override
  String toString() => 'CloudSourceMisconfigured($kind)';
}

/// Opens every cloud provider of the app and closes it. Whoever opens one
/// gives it back.
final class CloudConnections {
  CloudConnections({
    required this.http,
    required this.sourceOf,
    required this.blockOf,
  });
  final SourceHttpClient http;
  final CloudSource? Function(String kind) sourceOf;
  final CloudSourceCheck blockOf;

  final _open = Set<StorageProvider>.identity();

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
    return _track(
      source(account.kind),
      CloudOpenRequest(
        http: http,
        root: root,
        user: account.account,
        accountUid: account.uid,
        storedAuth: cloudAuth(account.configJson),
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
    _open.add(provider);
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

  /// Closes [provider] when it is a [ClosableProvider]. A second call does
  /// nothing. Never throws.
  Future<void> giveBack(StorageProvider provider) async {
    if (!_open.remove(provider)) return;
    if (provider case final ClosableProvider closable) {
      try {
        await closable.close();
      } on Object catch (e) {
        _log.warning('cloud provider close failed (${e.runtimeType})');
      }
    }
  }

  /// Starts to give back everything that is still open.
  Future<void> closeAll() => Future.wait(_open.toList().map(giveBack));
}
