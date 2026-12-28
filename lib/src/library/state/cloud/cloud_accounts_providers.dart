import 'dart:async' show Timer, unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart'
    show RangeReadProvider, StorageProvider, ThumbnailProvider;
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../database/state/database_providers.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/async/serial_chain.dart';
import '../../../platform/domain/network_cost.dart';
import '../../../platform/state/network_cost_provider.dart';
import '../../../platform/state/platform_providers.dart';
import '../../../playback/state/cover_providers.dart';
import '../../data/cloud/cloud_account_repository.dart';
import '../../data/cloud/cloud_accounts_query.dart';
import '../../data/cloud/cloud_connections.dart';
import '../../data/cloud/cloud_cover_redo.dart';
import '../../data/cloud/cloud_cover_ref_import.dart';
import '../../data/cloud/enrich_runner.dart';
import '../../data/cloud/listing_runner.dart';
import '../../domain/cloud/network_rules.dart';
import '../../domain/cloud/sync_schedule.dart';
import '../scan/album_grouping_settings.dart';
import '../scan/duplicate_hiding.dart';
import '../scan/read_rules_settings.dart';
import '../scan/scan_miss_queue.dart';
import 'cloud_account_prefs_provider.dart';
import 'cloud_play_touch.dart' show cloudSidecarCoverImportProvider;
import 'cloud_settings.dart';
import 'cloud_sync_controller.dart';

final _coverRecoveryLog = Logger('library.cloud.cover_recovery');

/// Debounce before evicted cloud cover keys trigger recovery. Overridable in
/// tests so eviction flows settle without real delays.
final cloudCoverMissDebounceProvider = Provider<Duration>(
  (_) => const Duration(seconds: 2),
);

/// Application-owned dependencies. Share the host limiter with playback.
typedef CloudServices = ({
  CloudConnections connections,
  CloudTagDecoder decode,
  SaveCloudCover saveCover,
  bool Function() metered,
});

final cloudServicesProvider = Provider<CloudServices>(
  (_) => throw UnimplementedError('Override at the app root'),
);

/// Borrows [storage], or nothing when the services were never read: then it was
/// not opened by the connections.
void Function() borrowCloudStorage(
  ProviderContainer container,
  StorageProvider storage,
) => container.read(cloudServicesProvider.exists)
    ? container.read(cloudServicesProvider).connections.borrow(storage)
    : () {};

/// App exit does not dispose the providers, so open connections are closed here.
Future<void> closeCloudConnectionsOnExit(ProviderContainer container) async {
  if (!container.read(cloudServicesProvider.exists)) return;
  await container.read(cloudServicesProvider).connections.closeAll();
}

final cloudAccountsProvider = StreamProvider<List<CloudAccountView>>(
  (ref) => CloudAccountsQuery(ref.watch(appDatabaseProvider)).watch(),
);

final cloudSyncProvider = Provider<CloudSyncController>((ref) {
  CloudServices services() => ref.read(cloudServicesProvider);
  final db = ref.watch(appDatabaseProvider);
  final duplicates = ref.watch(duplicateHidingProvider);
  final albumGrouping = ref.watch(albumGroupingRunnerProvider);
  final launchedAt = DateTime.now();
  CloudNetwork network() => CloudNetwork(
    // Only a device with a data plan waits for Wi-Fi; elsewhere the switch
    // that lifts the wait is not shown.
    metered: ref.read(mobileDataDeviceProvider) && services().metered(),
    useMeteredData: ref.read(cloudUseMeteredDataProvider),
  );
  final controller = CloudSyncController(
    db,
    () => services().connections,
    (provider) => provider is RangeReadProvider
        ? EnrichRunner.ranged(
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
    network: network,
    interval: () => fullScanInterval(
      ref.read(cloudFullRescanIntervalProvider),
      launchedAt: launchedAt,
    ),
    coverThumbnails: (sourceId, provider, cancel) async {
      if (provider is! ThumbnailProvider) return;
      await ref
          .read(cloudSidecarCoverImportProvider)
          .loadMissingListed(sourceId, provider, cancel);
    },
    maintenance: () async {
      await duplicates.apply();
      final now = DateTime.now().millisecondsSinceEpoch;
      await repairLegacyMissingPolicyExcluded(db, now: now);
      await collectOrphanTracks(db, now: now);
    },
  );
  var disposed = false;
  final disposeCancel = CancelToken();
  final recoveryChain = SerialChain();
  late final CoverMissQueue coverMisses;
  Future<void> runCoverRecovery() async {
    while (!disposed && coverMisses.ready) {
      final keys = coverMisses.take();
      if (keys.isEmpty) continue;
      final connections = services().connections;
      final accounts = CloudAccountsQuery(db);
      CloudCoverRefImport? coverImport;
      final batchCancel = CancelToken();
      final detach = disposeCancel.listen(batchCancel.cancel);
      try {
        await recoverEvictedCloudCovers(
          db,
          keys,
          cancel: batchCancel,
          traitsOf: (kind) => connections.sourceOf(kind)?.traits,
          scheduleReread: controller.requestEnrich,
          fetchStoredCover: (sourceId, uid, coverRef, cancel) async {
            if (disposed ||
                cancel.isCancelled ||
                controller.status(uid).phase == SyncPhase.needsLogin) {
              return;
            }
            final account = await accounts.find(uid);
            if (disposed ||
                account == null ||
                account.source.deletedAt != null ||
                connections.blockOf(account.source.kind) != null) {
              return;
            }
            final provider = connections.openAccount(account.source);
            try {
              coverImport ??= CloudCoverRefImport(
                db,
                ref.read(appPathsProvider).cacheDir.path,
              );
              await coverImport!.load(sourceId, coverRef, provider, cancel);
            } finally {
              unawaited(connections.giveBack(provider));
            }
          },
        );
      } finally {
        detach();
      }
    }
  }

  coverMisses = CoverMissQueue(
    misses: ref.read(coverMissesProvider).misses,
    accepting: () => !disposed,
    timer: Timer.new,
    debounce: ref.read(cloudCoverMissDebounceProvider),
    onDue: () {
      unawaited(
        recoveryChain.run(runCoverRecovery).catchError((Object e) {
          if (e is Error) throw e;
          _coverRecoveryLog.warning(
            'cloud cover eviction recovery failed (${e.runtimeType})',
          );
        }),
      );
    },
  );
  ref.onDispose(() {
    disposed = true;
    disposeCancel.cancel();
    coverMisses.dispose();
    controller.dispose();
  });
  final cost = ref.watch(networkCostProvider);
  var previous = cost.current;
  final subscription = cost.changes.listen((level) {
    if (level == previous) return;
    final was = previous;
    previous = level;
    final back = was == NetworkCostLevel.offline;
    if (back || level == NetworkCostLevel.unmetered) controller.resumeWaiting();
    // Else a pass that failed offline keeps its songs dimmed until the timer.
    if (back) unawaited(controller.scheduled());
  });
  ref.onDispose(subscription.cancel);
  controller.startSchedule();
  return controller;
});

final cloudAccountRepositoryProvider = Provider<CloudAccountRepository>(
  (ref) => CloudAccountRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(cloudServicesProvider).connections,
    ref.watch(cloudSyncProvider),
    ref.watch(cloudAccountPrefsProvider.notifier),
    isOffline: () =>
        ref.read(networkCostProvider).current == NetworkCostLevel.offline,
    needsLogin: (uid) =>
        ref.read(cloudSyncProvider).status(uid).phase == SyncPhase.needsLogin,
  ),
);
