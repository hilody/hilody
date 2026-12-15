import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../../platform/domain/setting.dart';
import '../../../platform/state/local_audio_catalog_provider.dart';
import '../../../platform/state/media_permissions_provider.dart';
import '../../../platform/state/platform_providers.dart';
import '../../../platform/state/settings_providers.dart';
import '../../../playback/state/cover_providers.dart';
import '../../../storage/state/local_folder_source_provider.dart';
import '../custom_cover_providers.dart';
import '../../data/scan/ios_music_folder.dart';
import '../../data/scan/native_cover_maker.dart';
import '../../data/scan/native_tag_reader.dart';
import '../../data/scan/scan_pipeline.dart';
import '../../data/scan/track_gc_runner.dart';
import 'album_grouping_settings.dart';
import 'duplicate_hiding.dart';
import 'scan_controller.dart';
import 'read_rules_settings.dart';
import 'scan_settings.dart';

/// The scanner. It watches only the database and the app paths: settings,
/// permissions, catalog and native ports are read when a pass starts, so a
/// settings change never rebuilds it in the middle of a scan. Creating it
/// starts no timer and does no I/O.
final scanControllerProvider = Provider<ScanController>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final paths = ref.watch(appPathsProvider);
  int now() => DateTime.now().millisecondsSinceEpoch;
  final hiding = ref.watch(duplicateHidingProvider);
  listenDuplicateHiding(ref, hiding);
  final albumGroupingRunner = ref.watch(albumGroupingRunnerProvider);
  listenAlbumGrouping(ref, albumGroupingRunner);
  ScanPipelineDeps deps() => ScanPipelineDeps(
    db: db,
    source: ref.read(localFolderSourceProvider),
    permissions: ref.read(mediaPermissionsProvider),
    reader: const RustTagReader(),
    maker: const RustCoverMaker(),
    cacheDir: paths.cacheDir.path,
    rules: ref.read(currentScanRulesProvider),
    now: now,
    readRules: ref.read(currentReadRulesProvider),
    readRulesApplied: readAppliedFingerprints(ref.read(settingsStoreProvider)),
    applyDuplicateHiding: hiding.apply,
    albumGrouping: ref.read(currentAlbumGroupingProvider),
    runLibraryPasses: (keys) => albumGroupingRunner.run(baseTitleKeys: keys),
    onReadRulesApplied: (uid, fingerprint) => recordReadRulesApplied(
      ref.read(settingsStoreProvider),
      uid,
      fingerprint,
    ),
  );
  final controller = ScanController(
    beforePass: Platform.isIOS
        ? () async {
            final catalog = ref.read(localAudioCatalogProvider);
            final documents = await catalog.suggestedMusicFolder();
            if (documents != null) {
              await reopenIosFolders(db, documents, catalog);
            }
          }
        : null,
    runPass: (session, hooks, {required full}) =>
        runScanPass(deps(), session, hooks, full: full),
    runCoverMisses: (session, hooks, keys) =>
        runCoverMisses(deps(), session, hooks, keys),
    isSetupDone: () =>
        readSetting(ref.read(settingsStoreProvider), setupDoneSetting),
    collectGarbage: () async {
      await runTrackGc(db, now: now());
    },
    collectCoverFiles: () =>
        ref.read(customCoverControllerProvider).collectUnreferencedFiles(),
    coverMisses: ref.read(coverMissesProvider).misses,
  );
  ref.onDispose(controller.dispose);
  return controller;
});
