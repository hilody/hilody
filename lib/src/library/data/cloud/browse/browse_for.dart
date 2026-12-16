import '../../../../storage/data/subsonic/browse/subsonic_library_browse.dart';
import '../../../../storage/data/subsonic/subsonic_provider.dart';
import '../../../../storage/data/webdav/browse/webdav_folder_browse.dart';
import '../../../../storage/data/webdav/webdav_provider.dart';
import '../../../../storage/domain/cloud/storage_provider.dart';

/// Returns the browse capability adapter for [provider] bound to [accountUid],
/// or null if [provider] does not support cloud browsing.
///
/// Callers inspect the returned object with `is LibraryCloudBrowse` or
/// `is FolderCloudBrowse`.
Object? browseFor(StorageProvider provider, String accountUid) {
  if (accountUid.isEmpty) {
    throw ArgumentError.value(accountUid, 'accountUid', 'must not be empty');
  }
  return switch (provider) {
    SubsonicProvider() => SubsonicLibraryBrowse(
      provider,
      accountUid: accountUid,
    ),
    WebDavProvider() => WebDavFolderBrowse(provider, accountUid: accountUid),
    _ => null,
  };
}
