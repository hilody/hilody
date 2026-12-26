import 'package:hilody_source_api/hilody_source_api.dart';

import 'browse/subsonic_library_browse.dart';
import 'subsonic_client.dart';
import 'subsonic_provider.dart';

/// Subsonic accounts.
final class SubsonicSource implements CloudSource {
  const SubsonicSource();

  @override
  String get kind => 'subsonic';

  @override
  CloudSourceTraits get traits => const CloudSourceTraits(
    browseView: CloudBrowseView.library,
    savesCollections: true,
    scansIntoLibrary: false,
    hasFileNames: false,
    refreshesSongs: true,
    loginInKeyring: false,
    songsDirectlyInFolder: false,
  );

  @override
  Result<String, SourceAddressError> normalizeRoot(String input) =>
      normalizeHttpRoot(input);

  @override
  bool sameServer(String rootA, String rootB) => sameHttpServer(rootA, rootB);

  @override
  StorageProvider open(CloudOpenRequest request) {
    final address = switch (SourceAddress.parse(request.root ?? '')) {
      Ok(:final value) => value,
      Err(:final error) => throw ArgumentError(error.name),
    };
    final user = request.user;
    if (user == null) throw const SourceError(SourceErrorKind.authFailed);
    final password = request.password;
    return SubsonicProvider(
      password == null
          ? SubsonicClient.restore(request.http, address, user, {
              'auth': request.storedAuth,
            })
          : SubsonicClient.login(request.http, address, user, password),
    );
  }

  @override
  Object? browse(StorageProvider provider, String accountUid) {
    if (accountUid.isEmpty) {
      throw ArgumentError.value(accountUid, 'accountUid', 'must not be empty');
    }
    return provider is SubsonicProvider
        ? SubsonicLibraryBrowse(provider, accountUid: accountUid)
        : null;
  }
}
