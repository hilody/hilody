import 'dart:async' show Completer, Timer, unawaited;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:hilody_source_api/hilody_source_api.dart';

import 'package:hilody_source_api/net.dart';

import '../../../database/database.dart' show RemoteLibraryFolder, SourceKind;
import '../../../database/remote_library_folders.dart'
    show CloudAccountDeleteCounts, cloudAccountDeleteCounts;
import '../../../database/state/database_providers.dart';
import '../../../database/track_visibility.dart';
import '../../../extension/domain/cloud_source_block.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../media/domain/cloud_account_states.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/state/stream_store_provider.dart';
import '../../../platform/state/network_cost_provider.dart';
import '../../../playback/state/cloud_account_resolver.dart';
import '../../data/cloud/cloud_account_repository.dart';
import '../../data/cloud/cloud_connections.dart';
import '../../data/cloud/cloud_cover_redo.dart';
import '../../data/cloud/enrich_runner.dart';
import '../../data/cloud/playback/cloud_account_sessions.dart';
import 'cloud_accounts_providers.dart';
import 'cloud_login_vault_provider.dart';
import 'cloud_play_touch.dart';
import 'cloud_sync_controller.dart';

export 'package:hilody_source_api/hilody_source_api.dart'
    show
        CancelToken,
        Err,
        Ok,
        Result,
        SourceAddress,
        SourceAddressError,
        SourceError,
        SourceErrorKind,
        StorageProvider,
        sourceHostKey;

export '../../../database/database.dart' show RemoteLibraryFolder;
export '../../../database/remote_library_folders.dart'
    show CloudAccountDeleteCounts;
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
  final connections = CloudConnections(
    http: http,
    sourceOf: (kind) =>
        ref.read(extensionRegistryProvider).cloudSource(kind)?.source,
    blockOf: (kind) => ref.read(cloudSourceBlockProvider(kind)),
    vault: () => ref.read(cloudLoginVaultProvider),
  );
  // Providers start to close before their client does.
  ref.onDispose(() => unawaited(connections.closeAll()));
  ref.onDispose(http.close);

  return (
    connections: connections,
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
    .family<StorageProvider, String>((ref, uid) async {
      final repo = ref.watch(cloudAccountRepositoryProvider);
      final row = await repo.accounts.live(uid);
      if (!ref.mounted) throw StateError('Unknown cloud account');
      final connections = repo.connections;
      connections.usable(row.source.kind);
      final provider = connections.openAccount(row.source);
      ref.onDispose(() => unawaited(connections.giveBack(provider)));
      // Only a held connection must be let go while the page still listens.
      if (provider is ClosableProvider) {
        final remove = ref.read(cloudAccountSessionsProvider).addDropListener((
          dropped,
        ) {
          if (dropped == uid) ref.invalidateSelf();
        });
        ref.onDispose(remove);
      }
      return provider;
    });

Future<void> retryCloudAccount(WidgetRef ref, String uid) async {
  final sync = ref.read(cloudSyncProvider);
  final repo = ref.read(cloudAccountRepositoryProvider);
  final current = sync.beginRetry(uid);
  final row = await repo.accounts.find(uid);
  final connections = repo.connections;
  if (!current() ||
      row == null ||
      row.source.deletedAt != null ||
      connections.blockOf(row.source.kind) != null) {
    return;
  }
  SourceError? failure;
  StorageProvider? provider;
  try {
    provider = connections.openAccount(row.source);
    final opened = provider;
    final result = await connections.use(
      opened,
      () => opened.connect(cancel: CancelToken()),
    );
    if (result case Err(:final error)) failure = error;
  } on SourceError catch (error) {
    failure = error;
  } finally {
    if (provider != null) unawaited(connections.giveBack(provider));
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

/// Lends [body] the connection that account [uid] plays through, opening it
/// only when nothing is playing from it, and takes it back when [body] ends,
/// also with an error. The token is cancelled when the account is removed or
/// signs in again. A removed, locked or unknown account is not opened; a
/// refused login is reported like one of a song.
Future<Result<T, SourceError>> withCloudAccount<T>(
  WidgetRef ref,
  String uid,
  LentWork<T> body,
) => _lend(
  ref.read(cloudAccountSessionsProvider),
  ref.read(cloudServicesProvider).connections,
  uid,
  body,
);

/// [withCloudAccount] for work that outlives a page, with the [Ref] of a
/// provider or notifier.
Future<Result<T, SourceError>> withCloudAccountFrom<T>(
  Ref ref,
  String uid,
  LentWork<T> body,
) => _lend(
  ref.read(cloudAccountSessionsProvider),
  ref.read(cloudServicesProvider).connections,
  uid,
  body,
);

/// What runs on a borrowed connection.
typedef LentWork<T> = Future<Result<T, SourceError>> Function(
  StorageProvider provider,
  CancelToken cancel,
);

Future<Result<T, SourceError>> _lend<T>(
  CloudAccountSessions sessions,
  CloudConnections connections,
  String uid,
  LentWork<T> body,
) async {
  await sessions.ready;
  final account = sessions.live(uid);
  if (account == null) {
    return const Err(SourceError(SourceErrorKind.notFound));
  }
  // The sessions never ask for the licence: a playing song plays to its end.
  if (connections.blockOf(account.kind) != null) {
    return const Err(SourceError(SourceErrorKind.protocol));
  }
  final StorageProvider provider;
  switch (sessions.providerFor(uid)) {
    case Ok(:final value):
      provider = value;
    case Err(:final error):
      return Err(
        SourceError(switch (error) {
          CloudProviderFailure.needsLogin => SourceErrorKind.authFailed,
          CloudProviderFailure.removed => SourceErrorKind.notFound,
          _ => SourceErrorKind.protocol,
        }),
      );
  }
  final cancel = CancelToken();
  final forget = sessions.addDropListener((dropped) {
    if (dropped == uid) cancel.cancel();
  });
  Result<T, SourceError> result;
  try {
    result = await connections.use(provider, () => body(provider, cancel));
  } on SourceError catch (error) {
    result = Err(error);
  } finally {
    forget();
  }
  // Not for a login that was replaced while [body] ran.
  if (result case Err(:final error)
      when error.kind == SourceErrorKind.authFailed && !cancel.isCancelled) {
    sessions.reportAuthFailed(uid);
  }
  return result;
}

/// Route cancellation reaches the network and stops pending commits before
/// mutation. Never return late successes.
CloudAccountRepository checkingRepository(
  CloudAccountRepository repo,
  CancelToken token,
) => CloudAccountRepository(
  repo.db,
  repo.connections,
  repo.sync,
  repo.events,
  defaultCancel: token,
  limit: repo.limit,
  isOffline: repo.isOffline,
  needsLogin: repo.needsLogin,
  wrapCheck: (provider) => _AccountCheck(repo.connections, provider, token),
);

class _AccountCheck implements StorageProvider, RemoteScanProvider {
  _AccountCheck(this.connections, this.provider, this.token);
  final CloudConnections connections;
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
  }) => _check(
    // The check may time out here while the request still runs.
    () => connections.use(provider, () => provider.connect(cancel: token)),
  );
  @override
  Future<Result<ScanProbe, SourceError>> probe(
    String folderKey, {
    required CancelToken cancel,
  }) => _check(
    () => connections.use(
      provider,
      () => (provider as RemoteScanProvider).probe(folderKey, cancel: token),
    ),
  );

  // This adapter is private to add/edit. No browsing, media or listing calls.
  @override
  Never noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Account check only');
}

final _names = StreamProvider.autoDispose((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.sources)
        ..where((s) => s.kind.isNotIn([SourceKind.local, SourceKind.plugin])))
      .watch()
      .map(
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

/// A result may still be on screen after its account was removed. Only a
/// tombstone is evidence of removal.
Future<bool> cloudAccountRemoved(
  ProviderContainer container,
  String uid,
) async {
  final db = container.read(appDatabaseProvider);
  final row = await (db.select(
    db.sources,
  )..where((s) => s.uid.equals(uid))).getSingleOrNull();
  return row?.deletedAt != null;
}

/// Maps a cloud track's DB state ([removed], [gone]) and live sync [status] to
/// [CloudAvailability], shared by list rows and song menu headers.
CloudAvailability cloudAvailabilityOf({
  required bool removed,
  required CloudSourceBlock? block,
  required bool gone,
  required CloudSyncStatus? status,
  bool offline = false,
}) => removed
    ? CloudAvailability.removed
    : block != null
    ? CloudAvailability.unusable
    : gone
    ? CloudAvailability.gone
    // The system's word wins over what the last sync saw.
    : offline
    ? CloudAvailability.offline
    : switch (status?.phase) {
        SyncPhase.needsLogin => CloudAvailability.needsLogin,
        // Even a "no route" error: the device does have a network here.
        SyncPhase.failed => CloudAvailability.unreachable,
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
  Future<bool> Function()? readCached,
}) async {
  final uid = info.cloudSourceUid;
  if (uid == null) return null;
  final name = sourceName?.trim() ?? '';
  final kind = info.cloudSourceKind ?? '';
  // Without cloud set up there is no registry to ask.
  CloudSourceBlock? block;
  var refreshesSongs = false;
  if (container.read(cloudAccountResolverProvider) != null) {
    block = container.read(cloudSourceBlockProvider(kind));
    final source = container.read(extensionRegistryProvider).cloudSource(kind);
    refreshesSongs = source?.source.traits.refreshesSongs ?? false;
  }
  final status = sourceRemoved || block != null || info.cloudGone
      ? null
      : await readCloudSyncStatus(container, uid, limit: limit);
  // Without cloud set up there is no network source to ask either.
  var offline =
      container.read(cloudAccountResolverProvider) != null &&
      container.read(networkCostProvider).current == NetworkCostLevel.offline;
  // A stored song needs no network, so its lack must not hide that the
  // account has to sign in again.
  if (offline && status?.phase == SyncPhase.needsLogin) {
    offline =
        !await (readCached?.call() ??
            readTrackCached(container, [info.id.value]));
  }
  return (
    uid: uid,
    kind: kind,
    name: name,
    availability: cloudAvailabilityOf(
      removed: sourceRemoved,
      block: block,
      gone: info.cloudGone,
      status: status,
      offline: offline,
    ),
    block: block,
    refreshesSongs: refreshesSongs,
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
  final block = ref.watch(cloudSourceBlockProvider(row.kind));
  final source = ref.watch(extensionRegistryProvider).cloudSource(row.kind);
  final status = row.removed || block != null
      ? null
      : ref.watch(cloudStatusProvider(uid)).value;
  final availability = cloudAvailabilityOf(
    removed: row.removed,
    block: block,
    gone: identity.gone,
    status: status,
    offline:
        ref.watch(networkOfflineProvider) &&
        !(status?.phase == SyncPhase.needsLogin &&
            ref.watch(
              cachedTrackIdsProvider.select(
                (ids) => ids.value?.contains(track.id.value) ?? false,
              ),
            )),
  );
  return (
    uid: uid,
    kind: row.kind,
    name: row.name,
    availability: availability,
    block: block,
    refreshesSongs: source?.source.traits.refreshesSongs ?? false,
  );
});
