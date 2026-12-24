import 'package:hilody_source_api/hilody_source_api.dart';

import 'package:hilody_source_api/net.dart';

import '../data/subsonic/subsonic_client.dart';
import '../data/subsonic/subsonic_provider.dart';

/// The caller owns the account's HTTP client. Pass exactly one of
/// [password] for a new login or [storedAuth] for an existing account.
SubsonicProvider createSubsonicProvider({
  required SourceHttpClient client,
  required SourceAddress address,
  required String username,
  String? password,
  Map<String, Object?>? storedAuth,
}) {
  if ((password == null) == (storedAuth == null)) {
    throw ArgumentError('Supply exactly one of password or storedAuth');
  }
  return SubsonicProvider(
    password != null
        ? SubsonicClient.login(client, address, username, password)
        : SubsonicClient.restore(client, address, username, {
            'auth': storedAuth,
          }),
  );
}
