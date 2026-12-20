import 'dart:async' show Completer, Timer, unawaited;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../../database/database.dart' show RemoteLibraryFolder;
import '../../../database/remote_library_folders.dart'
    show CloudAccountDeleteCounts, cloudAccountDeleteCounts;
import '../../../database/state/database_providers.dart';
import '../../../database/track_visibility.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../../media/domain/cloud_account_states.dart';
import '../../../media/domain/track_info.dart';
import '../../../platform/domain/network_cost.dart';
import '../../../platform/state/network_cost_provider.dart';
import '../../../playback/state/cloud_account_resolver.dart';
import '../../../storage/data/net/host_limiter.dart';
import '../../../storage/data/net/source_http_client.dart';
import '../../../storage/data/subsonic/subsonic_client.dart';
import '../../../storage/data/subsonic/subsonic_provider.dart';
import '../../../storage/data/webdav/webdav_client.dart';
import '../../../storage/data/webdav/webdav_provider.dart';
import '../../../storage/domain/cloud/connection_result.dart';
import '../../../storage/domain/cloud/remote_scan_provider.dart';
import '../../../storage/domain/cloud/scan_probe.dart';
import '../../../storage/domain/cloud/source_error.dart';
import '../../../storage/domain/cloud/storage_provider.dart';
import '../../../storage/domain/net/source_address.dart';
import '../../data/cloud/cloud_account_repository.dart';
import '../../data/cloud/cloud_accounts_query.dart' show CloudAccount;
import '../../data/cloud/cloud_address.dart';
import '../../data/cloud/cloud_cover_redo.dart';
import '../../data/cloud/cloud_credentials.dart';
import '../../data/cloud/enrich_runner.dart';
import 'cloud_accounts_providers.dart';
import 'cloud_sync_controller.dart';

export '../../../database/database.dart' show RemoteLibraryFolder;
export '../../../database/remote_library_folders.dart'
    show CloudAccountDeleteCounts;
export '../../../foundation/async/cancel_token.dart';
export '../../../foundation/result.dart';
export '../../../storage/domain/cloud/source_error.dart';
export '../../../storage/domain/cloud/storage_provider.dart';
export '../../../storage/domain/net/source_address.dart';
export '../../data/cloud/cloud_account_repository.dart'
    show
        AccountPrefill,
        AccountResult,
        Added,
        AlreadyAdded,
        Edited,
        DuplicateOf,
        DifferentRoot,
        NeedsFolderDecision,
        NeedsPassword;
export '../../data/cloud/cloud_accounts_query.dart' show CloudAccountView;
export '../../data/cloud/cloud_address.dart' show sameCloudOrigin;
export 'cloud_accounts_providers.dart';
export 'cloud_sync_controller.dart' show CloudSyncStatus, SyncPhase;

/// Install once at the composition root. Playback shares the same limiter.
/// When [limiter] is omitted, a [HostLimiter] wired to [networkCostProvider]
/// is created and disposed with the provider container.
Override cloudServicesOverride({
  HostLimiter? limiter,
  bool Function()? metered,
  required CloudTagDecoder decode,
  required SaveCloudCover saveCover,
}) => cloudServicesProvider.overrideWith((ref) {
  final NetworkCost? cost = limiter == null
      ? ref.read(networkCostProvider)
      : null;
  final activeLimiter = limiter ?? HostLimiter(cost: cost);
  if (limiter == null) {
    ref.onDispose(() => unawaited(activeLimiter.dispose()));
  }
  final http = SourceHttpClient(
    limiter: activeLimiter,
    isOffline: cost == null
        ? null
        : () => cost.current == NetworkCostLevel.offline,
  );
  ref.onDispose(http.close);
  StorageProvider factory(
    String kind,
    SourceAddress address,
    String user, {
    String? password,
    Map<String, Object?>? storedAuth,
  }) {
    if (kind == 'subsonic') {
      return SubsonicProvider(
        password == null
            ? SubsonicClient.restore(http, address, user, {'auth': storedAuth})
            : SubsonicClient.login(http, address, user, password),
      );
    }
    final pass =
        password ??
        (storedAuth == null ? null : webDavPrefillPassword(storedAuth));
    if (kind != 'webdav' || pass == null) {
      throw const SourceError(SourceErrorKind.authFailed);
    }
    return WebDavProvider(WebDavClient(http, address, user, pass));
  }

  return (
    factory: factory,
    metered:
        metered ??
        () =>
            ref.read(networkCostProvider).current != NetworkCostLevel.unmetered,
    decode: decode,
    saveCover: saveCover,
  );
});

final cloudStatusProvider = StreamProvider.autoDispose
    .family<CloudSyncStatus, String>(
      (ref, uid) => ref.watch(cloudSyncProvider).watch(uid),
    );

final cloudSongCountProvider = StreamProvider.autoDispose.family<int, String>((
  ref,
  uid,
) {
  final db = ref.watch(appDatabaseProvider);
  return db
      .customSelect(
        'SELECT COUNT(*) AS n FROM tracks t JOIN sources s ON s.id=t.source_id '
        "WHERE s.uid=? AND ${visibleTrackWhere('t')}",
        variables: [Variable(uid)],
        readsFrom: {db.tracks, db.sources},
      )
      .watchSingle()
      .map((r) => r.read<int>('n'));
});

/// Visible Library track counts for [uid] read from one snapshot before
/// deleting the account, using the same retention rule as `retireCloudAccount`.
final cloudDeleteSongCountsProvider = FutureProvider.autoDispose
    .family<CloudAccountDeleteCounts, String>((ref, uid) {
      final db = ref.watch(appDatabaseProvider);
      return cloudAccountDeleteCounts(db, uid);
    }, retry: (_, _) => null);

final cloudLibraryFoldersProvider = StreamProvider.autoDispose
    .family<List<RemoteLibraryFolder>, String>(
      (ref, uid) =>
          ref.watch(cloudAccountRepositoryProvider).libraryFolders(uid),
    );

final cloudFoldersProvider = StreamProvider.autoDispose
    .family<Set<String>, String>(
      (ref, uid) => ref
          .watch(cloudAccountRepositoryProvider)
          .libraryFolders(uid)
          .map((folders) => folders.map((e) => e.folderKey).toSet()),
    );

final cloudStorageProvider = FutureProvider.autoDispose
    .family<StorageProvider, String>(
      (ref, uid) => _restore(ref.watch(cloudAccountRepositoryProvider), uid),
    );

Future<StorageProvider> _restore(
  CloudAccountRepository repo,
  String uid,
) async {
  final row = await repo.accounts.live(uid);
  return _providerFor(repo, row);
}

StorageProvider _providerFor(CloudAccountRepository repo, CloudAccount row) {
  return repo.factory(
    row.source.kind,
    cloudAddressOf(row.source, row.mount),
    row.source.account!,
    storedAuth: cloudAuth(row.source.configJson),
  );
}

Future<void> retryCloudAccount(WidgetRef ref, String uid) async {
  final sync = ref.read(cloudSyncProvider);
  final repo = ref.read(cloudAccountRepositoryProvider);
  final current = sync.beginRetry(uid);
  final row = await repo.accounts.find(uid);
  if (!current() || row == null || row.source.deletedAt != null) return;
  SourceError? failure;
  try {
    final result = await _providerFor(repo, row).connect(cancel: CancelToken());
    if (result case Err(:final error)) failure = error;
  } on SourceError catch (error) {
    failure = error;
  }
  if (!current()) return;
  final latest = await repo.accounts.find(uid);
  if (!current() || latest?.source != row.source) return;
  if (failure != null) {
    sync.reportError(uid, failure);
  } else {
    sync.clearAuthFailed(uid);
  }
}

/// Route cancellation reaches the network and stops pending commits before
/// mutation. Never return late successes.
CloudAccountRepository checkingRepository(
  CloudAccountRepository repo,
  CancelToken token,
) => CloudAccountRepository(
  repo.db,
  (kind, address, user, {password, storedAuth}) => _AccountCheck(
    repo.factory(
      kind,
      address,
      user,
      password: password,
      storedAuth: storedAuth,
    ),
    token,
  ),
  repo.sync,
  repo.events,
  defaultCancel: token,
);

class _AccountCheck implements StorageProvider, RemoteScanProvider {
  _AccountCheck(this.provider, this.token);
  final StorageProvider provider;
  final CancelToken token;
  // Share one budget across connect and any root probes. Queuing a write
  // after the final check has no deadline.
  final _elapsed = Stopwatch()..start();

  Future<Result<T, SourceError>> _check<T>(
    Future<Result<T, SourceError>> Function() request,
  ) async {
    if (token.isCancelled) {
      return const Err(SourceError(SourceErrorKind.cancelled));
    }
    final remaining = const Duration(seconds: 10) - _elapsed.elapsed;
    const timeout = Err<Never, SourceError>(
      SourceError(SourceErrorKind.timeout),
    );
    if (remaining <= Duration.zero) return timeout;
    final completer = Completer<Result<T, SourceError>>();
    final timer = Timer(remaining, () {
      if (!completer.isCompleted) completer.complete(timeout);
    });
    final removeListener = token.listen(() {
      if (!completer.isCompleted) {
        completer.complete(const Err(SourceError(SourceErrorKind.cancelled)));
      }
    });
    unawaited(
      request().then(
        (value) {
          if (!completer.isCompleted) {
            completer.complete(
              token.isCancelled
                  ? const Err(SourceError(SourceErrorKind.cancelled))
                  : value,
            );
          }
        },
        onError: (Object error, StackTrace stack) {
          if (!completer.isCompleted) {
            completer.completeError(error, stack);
          }
        },
      ),
    );
    try {
      return await completer.future;
    } finally {
      timer.cancel();
      removeListener();
    }
  }

  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) => _check(() => provider.connect(cancel: token));
  @override
  Future<Result<ScanProbe, SourceError>> probe(
    String folderKey, {
    required CancelToken cancel,
  }) => _check(
    () => (provider as RemoteScanProvider).probe(folderKey, cancel: token),
  );

  // This adapter is private to add/edit. No browsing, media or listing calls.
  @override
  Never noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Account check only');
}

final _names = StreamProvider.autoDispose((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(
    db.sources,
  )..where((s) => s.kind.isIn(['webdav', 'subsonic']))).watch().map(
    (rows) => {
      for (final row in rows)
        row.uid: (
          kind: row.kind,
          name: row.name,
          removed: row.deletedAt != null,
        ),
    },
  );
});

/// Maps a cloud track's DB state ([removed], [gone]) and live sync [status] to
/// [CloudAvailability], shared by list rows and song menu headers.
CloudAvailability cloudAvailabilityOf({
  required bool removed,
  required bool gone,
  required CloudSyncStatus? status,
}) => removed
    ? CloudAvailability.removed
    : gone
    ? CloudAvailability.gone
    : switch (status?.phase) {
        SyncPhase.needsLogin => CloudAvailability.needsLogin,
        SyncPhase.failed =>
          status?.error?.kind == SourceErrorKind.offline
              ? CloudAvailability.offline
              : CloudAvailability.unreachable,
        _ => CloudAvailability.available,
      };

/// Reads the live [CloudSyncStatus] of [uid] from [container] when cloud state
/// is wired into [container]; returns null when cloud is not bootstrapped or
/// status is unavailable.
Future<CloudSyncStatus?> readCloudSyncStatus(
  ProviderContainer container,
  String uid, {
  Duration limit = const Duration(milliseconds: 500),
}) async {
  if (container.read(cloudAccountResolverProvider) == null) {
    return null;
  }
  final hold = container.listen(cloudStatusProvider(uid), (_, _) {});
  try {
    final current = hold.read();
    if (current.hasValue) return current.requireValue;
    if (current.hasError) return null;
    return await container.read(cloudStatusProvider(uid).future).timeout(limit);
  } on Object {
    return null;
  } finally {
    hold.close();
  }
}

/// Reads the current [CloudAccountState] of [info] for one-shot loaders (song
/// menus), reusing [cloudAvailabilityOf] so menu headers match list rows.
Future<CloudAccountState?> readCloudAccountState(
  ProviderContainer container,
  TrackInfo info, {
  required String? sourceName,
  required bool sourceRemoved,
  Duration limit = const Duration(milliseconds: 500),
}) async {
  final uid = info.cloudSourceUid;
  if (uid == null) return null;
  final name = sourceName?.trim() ?? '';
  final kind = info.cloudSourceKind ?? '';
  final status = sourceRemoved || info.cloudGone
      ? null
      : await readCloudSyncStatus(container, uid, limit: limit);
  return (
    uid: uid,
    kind: kind,
    name: name,
    availability: cloudAvailabilityOf(
      removed: sourceRemoved,
      gone: info.cloudGone,
      status: status,
    ),
  );
}

/// The composition root supplies the track mapping once cloud identity is
/// available on TrackInfo. No per-song database query is needed when scrolling.
Override cloudAccountStatesOverride(
  CloudTrackIdentity? Function(TrackInfo) identify,
) => cloudAccountResolverProvider.overrideWithValue((ref, track) {
  final identity = identify(track);
  if (identity == null) return null;
  final uid = identity.uid;
  final row = ref.watch(_names.select((async) => async.value?[uid]));
  if (row == null) return null;
  final status = row.removed ? null : ref.watch(cloudStatusProvider(uid)).value;
  final availability = cloudAvailabilityOf(
    removed: row.removed,
    gone: identity.gone,
    status: status,
  );
  return (uid: uid, kind: row.kind, name: row.name, availability: availability);
});
