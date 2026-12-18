import 'dart:async' show Timer, unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../database/state/database_providers.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/async/serial_chain.dart';
import '../../../platform/domain/network_cost.dart';
import '../../../platform/state/network_cost_provider.dart';
import '../../../platform/state/platform_providers.dart';
import '../../../playback/state/cover_providers.dart';
import '../../../storage/data/subsonic/subsonic_provider.dart';
import '../../../storage/data/webdav/webdav_provider.dart';
import '../../data/cloud/cloud_account_repository.dart';
import '../../data/cloud/cloud_accounts_query.dart';
import '../../data/cloud/cloud_address.dart';
import '../../data/cloud/cloud_cover_redo.dart';
import '../../data/cloud/cloud_credentials.dart';
import '../../data/cloud/enrich_runner.dart';
import '../../data/cloud/subsonic/subsonic_cover_import.dart';
import '../../domain/cloud/network_rules.dart';
import '../../domain/cloud/sync_schedule.dart';
import '../scan/album_grouping_settings.dart';
import '../scan/duplicate_hiding.dart';
import '../scan/read_rules_settings.dart';
import '../scan/scan_miss_queue.dart';
import 'cloud_account_prefs_provider.dart';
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
  CloudNetwork network() => CloudNetwork(
    metered: services().metered(),
    useMeteredData: ref.read(cloudUseMeteredDataProvider),
  );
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
    network: network,
    interval: () => fullScanInterval(
      ref.read(cloudFullRescanIntervalProvider),
      launchedAt: launchedAt,
    ),
    maintenance: () async {
      await duplicates.apply();
      await collectOrphanTracks(db, now: DateTime.now().millisecondsSinceEpoch);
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
      final accounts = CloudAccountsQuery(db);
      SubsonicCoverImport? subsonicImport;
      final batchCancel = CancelToken();
      final detach = disposeCancel.listen(batchCancel.cancel);
      try {
        await recoverEvictedCloudCovers(
          db,
          keys,
          cancel: batchCancel,
          // Present and saved-remote WebDAV recovery stay disabled here until
          // CloudSyncController exposes a pause-preserving queued enrich entry
          // and counts pending saved-remote covers; resetting
          // cover_scan_version = 0 lets the next regular sync recover them.
          recoverSubsonicRemote: (sourceId, uid, coverRef, cancel) async {
            if (disposed ||
                cancel.isCancelled ||
                controller.status(uid).phase == SyncPhase.needsLogin) {
              return;
            }
            final account = await accounts.find(uid);
            if (disposed ||
                account == null ||
                account.source.deletedAt != null ||
                account.source.kind != SourceKind.subsonic) {
              return;
            }
            final src = account.source;
            final provider = services().factory(
              src.kind,
              cloudAddressOf(src, account.mount),
              src.account!,
              storedAuth: cloudAuth(src.configJson),
            );
            if (provider is! SubsonicProvider) return;
            subsonicImport ??= SubsonicCoverImport(
              db,
              ref.read(appPathsProvider).cacheDir.path,
            );
            await subsonicImport!.load(
              sourceId,
              coverRef,
              provider.client,
              cancel,
            );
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
