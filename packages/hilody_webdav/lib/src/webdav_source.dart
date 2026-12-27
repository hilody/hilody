import 'package:hilody_source_api/hilody_source_api.dart';

import 'browse/webdav_folder_browse.dart';
import 'webdav_client.dart';
import 'webdav_provider.dart';

/// WebDAV accounts.
final class WebDavSource implements CloudSource {
  const WebDavSource();

  @override
  String get kind => 'webdav';

  @override
  CloudSourceTraits get traits => const CloudSourceTraits(
    browseView: CloudBrowseView.folder,
    savesCollections: false,
    scansIntoLibrary: true,
    hasFileNames: true,
    refreshesSongs: false,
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
    final password = request.password ?? request.storedAuth?['password'];
    if (password is! String) {
      throw const SourceError(SourceErrorKind.authFailed);
    }
    return WebDavProvider(WebDavClient(request.http, address, user, password));
  }

  @override
  Object? browse(StorageProvider provider, String accountUid) {
    if (accountUid.isEmpty) {
      throw ArgumentError.value(accountUid, 'accountUid', 'must not be empty');
    }
    return provider is WebDavProvider
        ? WebDavFolderBrowse(provider, accountUid: accountUid)
        : null;
  }
}
