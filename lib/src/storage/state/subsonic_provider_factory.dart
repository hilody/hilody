import '../data/subsonic/subsonic_client.dart';
import '../data/subsonic/subsonic_provider.dart';
import '../data/net/source_http_client.dart';
import '../domain/net/source_address.dart';

/// The caller owns the account's HTTP client.
SubsonicProvider createSubsonicProvider({
  required SourceHttpClient client,
  required SourceAddress address,
  required String username,
  required String password,
}) =>
    SubsonicProvider(SubsonicClient.login(client, address, username, password));
