import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/database.dart';
import '../../../database/state/database_providers.dart';
import '../../../platform/domain/network_cost.dart';
import '../../../platform/state/network_cost_provider.dart';
import '../../../platform/state/platform_providers.dart';
import '../../../storage/data/webdav/webdav_provider.dart';
import '../../data/cloud/cloud_account_repository.dart';
import '../../data/cloud/cloud_accounts_query.dart';
import '../../data/cloud/cloud_cover_redo.dart';
import '../../data/cloud/enrich_runner.dart';
import '../../domain/cloud/network_rules.dart';
import '../../domain/cloud/sync_schedule.dart';
import '../scan/album_grouping_settings.dart';
import '../scan/duplicate_hiding.dart';
import '../scan/read_rules_settings.dart';
import 'cloud_account_prefs_provider.dart';
import 'cloud_settings.dart';
import 'cloud_sync_controller.dart';

/// Application-owned dependencies. Share the host limiter with playback.
typedef CloudServices = ({
  CloudFactory factory,
  CloudTagDecoder decode,
  SaveCloudCover saveCover,
  bool Function() metered,
});

final cloudServicesProvider = Provider<CloudServices>(
  (_) => throw UnimplementedError('Override at the app root'),
);

final cloudAccountsProvider = StreamProvider<List<CloudAccountView>>(
  (ref) => CloudAccountsQuery(ref.watch(appDatabaseProvider)).watch(),
);

final cloudSyncProvider = Provider<CloudSyncController>((ref) {
  CloudServices services() => ref.read(cloudServicesProvider);
  final db = ref.watch(appDatabaseProvider);
  final duplicates = ref.watch(duplicateHidingProvider);
  final albumGrouping = ref.watch(albumGroupingRunnerProvider);
  final launchedAt = DateTime.now();
  final controller = CloudSyncController(
    db,
    (kind, address, user, {password, storedAuth}) => services().factory(
      kind,
      address,
      user,
      password: password,
      storedAuth: storedAuth,
    ),
    (provider) => provider is WebDavProvider
        ? EnrichRunner.webDav(
            db,
            provider,
            ref.read(appPathsProvider).cacheDir,
            readRules: () => ref.read(currentReadRulesProvider),
            runLibraryPasses: (keys) => albumGrouping.run(baseTitleKeys: keys),
          )
        : EnrichRunner(
            db,
            rangeTagReader(provider, services().decode),
            covers: CloudCoverRedo(db, provider, services().saveCover),
            readRules: () => ref.read(currentReadRulesProvider),
            runLibraryPasses: (keys) => albumGrouping.run(baseTitleKeys: keys),
          ),
    network: () => CloudNetwork(
      metered: services().metered(),
      useMeteredData: ref.read(cloudUseMeteredDataProvider),
    ),
    interval: () => fullScanInterval(
      ref.read(cloudFullRescanIntervalProvider),
      launchedAt: launchedAt,
    ),
    maintenance: () async {
      await duplicates.apply();
      await collectOrphanTracks(db, now: DateTime.now().millisecondsSinceEpoch);
    },
  );
  ref.onDispose(controller.dispose);
  final cost = ref.watch(networkCostProvider);
  var previous = cost.current;
  final subscription = cost.changes.listen((level) {
    if (level == previous) return;
    previous = level;
    if (level == NetworkCostLevel.unmetered) controller.resumeWaiting();
  });
  ref.onDispose(subscription.cancel);
  controller.startSchedule();
  return controller;
});

final cloudAccountRepositoryProvider = Provider<CloudAccountRepository>(
  (ref) => CloudAccountRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(cloudServicesProvider).factory,
    ref.watch(cloudSyncProvider),
    ref.watch(cloudAccountPrefsProvider.notifier),
  ),
);
