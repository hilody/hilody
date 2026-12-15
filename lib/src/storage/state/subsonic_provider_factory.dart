import '../data/net/source_http_client.dart';
import '../domain/cloud/storage_provider.dart';
import '../domain/net/source_address.dart';

/// The caller owns the account's HTTP client.
StorageProvider createSubsonicProvider({
  required SourceHttpClient client,
  required SourceAddress address,
  required String username,
  required String password,
}) => throw UnimplementedError('subsonic adapter unavailable');
