import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../database/state/database_providers.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../data/cloud/browse/browse_track_writer.dart';
import '../../scan/album_grouping_settings.dart';
import '../../scan/read_rules_settings.dart';
import '../cloud_play_touch.dart';
import 'one_shot_storage_lookup.dart';

/// Single [BrowseTrackWriter] wired to the app database, read rules, album
/// grouping runner and background cloud cover import.
final browseTrackWriterProvider = Provider<BrowseTrackWriter>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final albumGrouping = ref.watch(albumGroupingRunnerProvider);
  final covers = ref.watch(cloudCoverRefImportProvider);
  final sidecarCovers = ref.watch(cloudSidecarCoverImportProvider);
  final lyricsMisses = ref.watch(cloudLyricsMissCacheProvider);
  final storageLookup = OneShotStorageLookup(ref);
  return BrowseTrackWriter(
    db,
    covers: covers,
    sidecarCovers: sidecarCovers,
    providerFor: storageLookup.resolve,
    useProvider: storageLookup.use,
    traitsOf: (kind) => cloudSourceTraitsOf(ref, kind),
    onNoLrc: lyricsMisses.mark,
    onLrcUpdated: lyricsMisses.clearLocator,
    readRules: () => ref.read(currentReadRulesProvider),
    runLibraryPasses: (keys) => albumGrouping.run(baseTitleKeys: keys),
  );
});
