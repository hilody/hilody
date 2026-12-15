import '../data/net/source_http_client.dart';
import '../domain/cloud/storage_provider.dart';
import '../domain/net/source_address.dart';

/// The caller owns the account's HTTP client. Pass exactly one of
/// [password] for a new login or [storedAuth] for an existing account.
/// WebDAV stores `{password}` in config_json.auth.
StorageProvider createWebDavProvider({
  required SourceHttpClient client,
  required SourceAddress address,
  required String username,
  String? password,
  Map<String, Object?>? storedAuth,
}) {
  if ((password == null) == (storedAuth == null)) {
    throw ArgumentError('Supply exactly one of password or storedAuth');
  }
  throw UnimplementedError('webdav adapter unavailable');
}
