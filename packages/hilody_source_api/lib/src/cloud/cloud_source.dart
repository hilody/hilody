import '../net/source_http_client.dart';
import '../net/source_address.dart';
import '../result.dart';
import 'source_error.dart';
import 'stored_login.dart';
import 'storage_provider.dart';

/// How the pages of a source are laid out. Asked before a provider exists.
enum CloudBrowseView { library, folder }

/// One kind of cloud source.
abstract interface class CloudSource {
  /// Stored in `sources.kind`: never changes.
  String get kind;
  CloudSourceTraits get traits;

  /// The text stored in `sources.root`. Account uids are hashed from it, so
  /// the same input must always give the same text. No credentials, no `?`.
  /// A source without an address returns `''`.
  Result<String, SourceAddressError> normalizeRoot(String input);

  /// Whether two normalized roots send the password to the same server.
  bool sameServer(String rootA, String rootB);

  /// Builds a provider without network. Returns a new object on every call.
  /// Throws [SourceError] `authFailed` when the credentials are missing. With
  /// `loginInKeyring` a missing login is only known at the first network call,
  /// which answers `authFailed`; `open` does not throw it.
  ///
  /// A source that holds one connection per account shares it itself, by
  /// [CloudOpenRequest.accountUid]. An opening with `accountUid` null never
  /// shares one.
  StorageProvider open(CloudOpenRequest request);

  /// `LibraryCloudBrowse`, `FolderCloudBrowse`, or null when [provider] is
  /// not a provider of this source.
  Object? browse(StorageProvider provider, String accountUid);
}

final class CloudOpenRequest {
  const CloudOpenRequest({
    required this.http,
    this.root,
    this.user,
    this.accountUid,
    this.password,
    this.storedAuth,
    this.login,
    this.loginGeneration,
  });

  /// Accepts every TLS certificate. Use it only for a server whose address the
  /// user typed. A service with a fixed domain must not send credentials
  /// through it.
  final SourceHttpClient http;

  /// Already through [CloudSource.normalizeRoot].
  final String? root;
  final String? user;

  /// Null when the opening is only a check (add, edit).
  final String? accountUid;

  /// A new login.
  final String? password;

  /// The login of an existing account.
  final Map<String, Object?>? storedAuth;

  /// Set instead of [storedAuth] for an account of a `loginInKeyring` source.
  final StoredLogin? login;

  /// Changes at every sign-in: a source shares a connection by
  /// `(accountUid, loginGeneration)`.
  final String? loginGeneration;
}

/// Traits decide which path the app takes. Interfaces are only how that path
/// calls the provider.
final class CloudSourceTraits {
  const CloudSourceTraits({
    required this.browseView,
    required this.savesCollections,
    required this.scansIntoLibrary,
    required this.hasFileNames,
    required this.refreshesSongs,
    required this.loginInKeyring,
    required this.songsDirectlyInFolder,
  });
  final CloudBrowseView browseView;

  /// Albums and playlists can be saved in the Library.
  final bool savesCollections;

  /// Library folders, scans and tag reading. A `locator` of such a source is
  /// parts joined by `/`: it starts with the key of the library folder, and
  /// the last part is a file name with an audio extension. Ids of the source
  /// go in the parts before it (`chat/message/name.mp3`). A wrong shape stops
  /// the whole scan; a missing extension means a lost song is never marked as
  /// lost.
  final bool scansIntoLibrary;

  /// The last part of a locator is a file name.
  final bool hasFileNames;

  /// One song can be asked again by its locator: the provider is then a
  /// `SongRefreshProvider`.
  final bool refreshesSongs;

  /// The login is kept in the device keyring, never in the database. Such an
  /// account is added by its own sign-in, not by address and password.
  final bool loginInKeyring;

  /// Songs sit directly in their library folder: the folder key is the first
  /// part of a locator, and the parts between it and the file name are ids the
  /// app never shows. Such a source leaves `CloudSongItem.relPath` empty, and
  /// names a folder with `displayPath`. Only with [scansIntoLibrary].
  final bool songsDirectlyInFolder;
}

/// Optional: a provider that holds a connection. Called once per open.
abstract interface class ClosableProvider {
  Future<void> close();
}
