import '../extension/hilody_extension.dart';
import '../extension/state/extension_registry.dart';
import 'state/cloud/cloud_accounts_providers.dart';
import 'ui/history/history_registration.dart';
import 'ui/library_browse_registration.dart';
import 'ui/playlist_common/playlist_registration.dart';
import 'ui/scan/library_scan_registration.dart';

/// Library and Playlists: nav entries and root pages. Each concern registers
/// from its own file.
class LibraryExtension implements HilodyExtension {
  const LibraryExtension();

  @override
  String get id => 'library';

  @override
  void register(ExtensionRegistry registry) {
    registerLibraryBrowse(registry);
    registerPlaylists(registry);
    registerHistory(registry);
    registerLibraryScan(registry);
    registry.addBeforeExitHook(closeCloudConnectionsOnExit);
  }
}
