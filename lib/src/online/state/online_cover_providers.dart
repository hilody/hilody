import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../database/state/database_providers.dart';
import '../../foundation/domain/stored_data.dart';
import '../../library/data/scan/native_cover_import.dart';
import '../../library/data/scan/native_cover_maker.dart';
import '../../media/domain/remote_cover_colors.dart';
import '../../platform/state/platform_providers.dart';
import '../../plugins/state/plugin_run_provider.dart';
import '../../plugins/state/plugin_store_providers.dart';
import '../data/cache/online_cover_cache.dart';
import '../data/cache/online_cover_colors.dart';
import 'online_playback_providers.dart';

/// Name of the folder that holds only downloaded plugin covers. The cache
/// deletes source folders and their files inside it, so it must never be
/// pointed at a folder that holds anything else.
const onlineCoversFolder = 'online-covers';

/// The cache folder for [cacheDir]; the one place that builds the path.
Directory onlineCoversDirectory(String cacheDir) =>
    Directory(p.join(cacheDir, onlineCoversFolder));

/// Refuses a root that is not the dedicated covers folder, so a wrong path
/// can never make the cache delete other files.
Directory checkedOnlineCoversRoot(Directory root) {
  if (p.basename(p.normalize(root.path)) != onlineCoversFolder) {
    throw ArgumentError.value(
      root.path,
      'root',
      'must be the "$onlineCoversFolder" folder',
    );
  }
  return root;
}

/// Where the cover cache keeps its files. Tests override it with a temp
/// folder named `online-covers`.
final onlineCoversRootProvider = Provider<Directory>(
  (ref) => onlineCoversDirectory(ref.read(appPathsProvider).cacheDir.path),
);

/// Turns downloaded images into the two JPEG sizes. Tests override it so
/// they do not need the native library.
final onlineCoverImporterProvider = Provider<CoverImporter>(
  (ref) => const RustCoverImporter(),
);

/// Covers of plugin items. App-lifetime: a plain provider that watches
/// nothing, so its queue, files and watcher outlive every rebuild around it.
/// The app hands it to the covers port in `lib/hilody.dart`.
final onlineRemoteCoversProvider = Provider<OnlineCoverCache>((ref) {
  final cache = OnlineCoverCache(
    rows: ref.read(pluginRowsProvider),
    database: ref.read(appDatabaseProvider),
    lockedIds: ref.read(onlineStreamingLocksProvider),
    root: checkedOnlineCoversRoot(ref.read(onlineCoversRootProvider)),
    client: ref.read(pluginHttpClientProvider),
    importer: ref.read(onlineCoverImporterProvider),
  );
  ref.onDispose(() => unawaited(cache.close()));
  return cache;
});

/// The same cache, as a category of the storage page.
final onlineCoverStorageProvider = Provider<StoredData>(
  (ref) => ref.watch(onlineRemoteCoversProvider),
);

/// Reads the colours of cached covers (the scanner's Rust call). Tests
/// override it so they do not need the native library.
final onlineCoverMakerProvider = Provider<CoverMaker>(
  (ref) => const RustCoverMaker(),
);

/// Colours of cached plugin covers, stored in `cover_colors`. App-lifetime:
/// read, never watched. The app hands it to the colours port in
/// `lib/hilody.dart`.
final onlineRemoteCoverColorsProvider = Provider<RemoteCoverColors>(
  (ref) => OnlineCoverColors(
    db: ref.read(appDatabaseProvider),
    maker: ref.read(onlineCoverMakerProvider),
    newScratchDir: ref.read(onlineRemoteCoversProvider).newScratchDir,
    now: () => DateTime.now().millisecondsSinceEpoch,
  ),
);
