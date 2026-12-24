import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;

import '../../../../database/remote_library_folders.dart';
import '../../../../database/state/database_providers.dart';
import '../../../../platform/state/network_cost_provider.dart';
import '../../../../storage/data/subsonic/subsonic_provider.dart';
import '../../../../storage/data/webdav/webdav_provider.dart';
import '../../../data/cloud/browse/account_browse_runner.dart';
import '../../../data/cloud/browse/browse_session_cache.dart';
import '../../../data/cloud/browse/browse_track_writer.dart';
import '../../../data/cloud/browse/folder_browse_service.dart';
import '../../../data/cloud/browse/library_browse_service.dart';
import '../../../data/cloud/cloud_accounts_query.dart';
import '../../scan/album_grouping_settings.dart';
import '../../scan/read_rules_settings.dart';
import '../cloud_account_prefs_provider.dart';
import '../cloud_account_states_impl.dart';
import '../cloud_play_touch.dart';

SourceError browseOperationError(Object error, String operation) {
  if (error is SourceError) return error;
  Logger('cloud.browse').warning('$operation failed (${error.runtimeType})');
  return const SourceError(SourceErrorKind.protocol);
}

/// Resolves the browse capability object (`LibraryCloudBrowse` and/or
/// `FolderCloudBrowse`) for [uid] under [cancel], or null if the account does
/// not support cloud browsing.
typedef CloudBrowseLookup = Future<Object?> Function(
  String uid,
  CancelToken cancel,
);

/// Auth hooks used by [AccountBrowseRunner] to check login state and report
/// 401 failures back to the sync controller.
typedef CloudBrowseAuth = ({
  bool Function(String uid) isNeedsLogin,
  void Function(String uid) reportAuthFailed,
});

/// Callback invoked when the user opens browse content on [uid].
typedef CloudBrowseTouch = Future<void> Function(String uid);

/// Returns live library folder keys for a folder-capable cloud account.
typedef LiveLibraryFolderKeysLookup = Future<Set<String>> Function(String uid);

/// Shared one-shot, non-retrying, cancellation- and disposal-safe helper for
/// resolving `cloudStorageProvider(uid)` without leaking container
/// subscriptions or triggering Riverpod retry backoffs.
///
/// Calls without a caller [CancelToken] (such as background cover-import
/// resolution) get a bounded [defaultTimeout] timer sharing the same cleanup.
final class OneShotStorageLookup {
  OneShotStorageLookup(
    this._ref, {
    this.defaultTimeout = AccountBrowseRunner.defaultTimeout,
    this._createTimer = Timer.new,
  }) {
    _ref.onDispose(_dispose);
  }

  final Ref _ref;
  final Duration defaultTimeout;
  final Timer Function(Duration duration, void Function() callback)
  _createTimer;
  bool _disposed = false;
  final _aborts = <void Function()>{};

  Future<StorageProvider> resolve(
    String uid, {
    CancelToken? cancel,
    Duration? timeout,
  }) async {
    if (_disposed || (cancel?.isCancelled ?? false)) {
      throw const SourceError(SourceErrorKind.cancelled);
    }

    final effectiveTimeout =
        timeout ?? (cancel == null ? defaultTimeout : null);
    final done = Completer<StorageProvider>();
    ProviderSubscription<AsyncValue<StorageProvider>>? sub;
    void Function()? removeCancel;
    Timer? timer;

    late final void Function() abort;

    void cleanup() {
      _aborts.remove(abort);
      timer?.cancel();
      timer = null;
      removeCancel?.call();
      removeCancel = null;
      final current = sub;
      sub = null;
      current?.close();
    }

    abort = () {
      if (!done.isCompleted) {
        done.completeError(const SourceError(SourceErrorKind.cancelled));
      }
      cleanup();
    };

    _aborts.add(abort);
    if (cancel != null) {
      removeCancel = cancel.listen(abort);
    }
    if (effectiveTimeout != null) {
      timer = _createTimer(effectiveTimeout, () {
        if (!done.isCompleted) {
          done.completeError(const SourceError(SourceErrorKind.timeout));
        }
        cleanup();
      });
    }

    if (_disposed || (cancel?.isCancelled ?? false)) {
      abort();
      return done.future;
    }
    if (done.isCompleted) {
      cleanup();
      return done.future;
    }

    try {
      var isInitial = true;
      sub = _ref.container.listen<AsyncValue<StorageProvider>>(
        cloudStorageProvider(uid),
        (_, next) {
          final initial = isInitial;
          isInitial = false;
          if (done.isCompleted) return;
          if (next.isLoading) {
            if (!initial && next.hasError && next.retrying) {
              done.completeError(next.error!, next.stackTrace);
              cleanup();
            }
            return;
          }
          if (next.hasError) {
            done.completeError(next.error!, next.stackTrace);
            cleanup();
          } else if (next.hasValue) {
            done.complete(next.requireValue);
            cleanup();
          }
        },
        fireImmediately: true,
      );
      if (done.isCompleted) {
        cleanup();
      }
      return await done.future;
    } finally {
      cleanup();
    }
  }

  void _dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final abort in _aborts.toList()) {
      abort();
    }
    _aborts.clear();
  }
}

/// Currently viewed cloud account uid for [kind], resolved from
/// [cloudAccountPrefsProvider] and the live accounts in [cloudAccountsProvider].
final viewedCloudAccountUidProvider = Provider.family<String?, String>((
  ref,
  kind,
) {
  final accounts = ref.watch(cloudAccountsProvider).value;
  if (accounts == null) return null;
  final kindUids = [
    for (final account in accounts)
      if (account.kind == kind) account.uid,
  ];
  if (kindUids.isEmpty) return null;
  return ref.watch(cloudAccountPrefsProvider).viewing(kind, kindUids);
});

/// Currently viewed [CloudAccountView] for [kind], or null when none is live.
final viewedCloudAccountProvider = Provider.family<CloudAccountView?, String>((
  ref,
  kind,
) {
  final uid = ref.watch(viewedCloudAccountUidProvider(kind));
  if (uid == null) return null;
  final accounts = ref.watch(cloudAccountsProvider).value;
  if (accounts == null) return null;
  for (final account in accounts) {
    if (account.uid == uid) return account;
  }
  return null;
});

/// Resolves the browse capability adapter for an account via
/// `cloudStorageProvider(uid)` and the connections, mapping missing/removed
/// accounts at the lookup boundary to [SourceErrorKind.notFound].
final cloudBrowseLookupProvider = Provider<CloudBrowseLookup>((ref) {
  final storageLookup = OneShotStorageLookup(ref);
  return (uid, cancel) async {
    try {
      final storage = await storageLookup.resolve(uid, cancel: cancel);
      // shortcut: [storage] may be given back by now, which is fine while no
      // source closes its provider. Keep the subscription until the browse
      // ends before adding a source that does.
      return ref.read(cloudServicesProvider).connections.browse(storage);
    } catch (error) {
      final unwrapped = error is ProviderException ? error.exception : error;
      if (unwrapped is SourceError) throw unwrapped;
      if (unwrapped is StateError) {
        throw const SourceError(SourceErrorKind.notFound);
      }
      rethrow;
    }
  };
});

/// Auth state and 401 reporting hooks wired to [cloudSyncProvider].
final cloudBrowseAuthProvider = Provider<CloudBrowseAuth>((ref) {
  return (
    isNeedsLogin: (uid) =>
        ref.read(cloudSyncProvider).status(uid).phase == SyncPhase.needsLogin,
    reportAuthFailed: (uid) =>
        ref.read(cloudSyncProvider).reportAuthFailed(uid),
  );
});

/// Touch hook wired to [cloudAccountRepositoryProvider] for recording account
/// activity when browse content is opened.
final cloudBrowseTouchProvider = Provider<CloudBrowseTouch>((ref) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return (uid) async {
    if (disposed) return;
    await ref.read(cloudAccountRepositoryProvider).events.touch(uid);
  };
});

/// Reads live library folder keys for [uid] from [appDatabaseProvider].
final liveLibraryFolderKeysProvider = Provider<LiveLibraryFolderKeysLookup>((
  ref,
) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return (uid) async {
    if (disposed) return const <String>{};
    final db = ref.read(appDatabaseProvider);
    final account = await CloudAccountsQuery(db).find(uid);
    if (disposed || account == null || account.source.deletedAt != null) {
      return const <String>{};
    }
    final folders = await liveRemoteLibraryFolders(db, account.source.id);
    return {for (final folder in folders) folder.folderKey};
  };
});

/// A UID survives server and username edits. Scan timestamps and display
/// names do not change the identity of a browse result.
Set<String> _editedAccounts(
  List<CloudAccountView>? previous,
  List<CloudAccountView> accounts,
) {
  if (previous == null) return const {};
  final old = {for (final a in previous) a.uid: (a.root, a.account)};
  return {
    for (final a in accounts)
      if (old.containsKey(a.uid) && old[a.uid] != (a.root, a.account)) a.uid,
  };
}

void retainBrowseAccounts(Ref ref, void Function(Set<String>) retain) {
  ref.listen(cloudAccountsProvider, (previous, next) {
    final accounts = next.value;
    if (accounts == null) return;
    final edited = _editedAccounts(previous?.value, accounts);
    retain({
      for (final a in accounts)
        if (!edited.contains(a.uid)) a.uid,
    });
  });
}

/// Session-scoped LRU cache shared across cloud browse services.
final browseSessionCacheProvider = Provider<BrowseSessionCache>((ref) {
  final cache = BrowseSessionCache();
  retainBrowseAccounts(ref, cache.retainAccounts);
  ref.onDispose(cache.clear);
  return cache;
});

/// One [AccountBrowseRunner] per cloud kind. Switching the viewed account
/// cancels in-flight calls for the previous account immediately.
final accountBrowseRunnerProvider =
    Provider.family<AccountBrowseRunner, String>((ref, kind) {
      final auth = ref.watch(cloudBrowseAuthProvider);
      final runner = AccountBrowseRunner(
        networkCost: () => ref.read(networkCostProvider).current,
        isNeedsLogin: auth.isNeedsLogin,
        reportAuthFailed: auth.reportAuthFailed,
        reportReachable: (uid) {
          if (ref.read(cloudSyncProvider.exists)) {
            ref.read(cloudSyncProvider).reportReachable(uid);
          }
        },
      );
      runner.setViewedAccount(ref.read(viewedCloudAccountUidProvider(kind)));
      ref.listen<String?>(viewedCloudAccountUidProvider(kind), (_, next) {
        runner.setViewedAccount(next);
      });
      ref.listen(cloudAccountsProvider, (previous, next) {
        final accounts = next.value;
        if (accounts == null) return;
        final edited = _editedAccounts(previous?.value, accounts);
        for (final account in accounts) {
          if (account.kind == kind && edited.contains(account.uid)) {
            ref.invalidate(cloudStorageProvider(account.uid));
          }
        }
        if (edited.contains(runner.viewedUid)) {
          runner.dispose();
          ref.invalidateSelf();
        }
      });
      ref.onDispose(runner.dispose);
      return runner;
    });

/// Clock used by cloud browse services for cache revalidation cooldowns.
final cloudBrowseClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Structured music-library browse service for [kind].
final libraryBrowseServiceProvider =
    Provider.family<LibraryBrowseService, String>((ref, kind) {
      final runner = ref.watch(accountBrowseRunnerProvider(kind));
      final cache = ref.watch(browseSessionCacheProvider);
      final lookup = ref.watch(cloudBrowseLookupProvider);
      final touch = ref.watch(cloudBrowseTouchProvider);
      final now = ref.watch(cloudBrowseClockProvider);
      final service = LibraryBrowseService(
        runner: runner,
        cache: cache,
        browseFor: (uid, cancel) async {
          final adapter = await lookup(uid, cancel);
          return adapter is LibraryCloudBrowse ? adapter : null;
        },
        touch: touch,
        now: now,
      );
      ref.onDispose(service.dispose);
      return service;
    });

/// Hierarchical folder browse service for [kind].
final folderBrowseServiceProvider =
    Provider.family<FolderBrowseService, String>((ref, kind) {
      final runner = ref.watch(accountBrowseRunnerProvider(kind));
      final cache = ref.watch(browseSessionCacheProvider);
      final db = ref.watch(appDatabaseProvider);
      final lookup = ref.watch(cloudBrowseLookupProvider);
      final liveKeys = ref.watch(liveLibraryFolderKeysProvider);
      final touch = ref.watch(cloudBrowseTouchProvider);
      final service = FolderBrowseService(
        runner: runner,
        cache: cache,
        db: db,
        browseFor: (uid, cancel) async {
          final adapter = await lookup(uid, cancel);
          return adapter is FolderCloudBrowse ? adapter : null;
        },
        liveLibraryFolderKeys: liveKeys,
        touch: touch,
      );
      ref.onDispose(service.dispose);
      return service;
    });

/// Single [BrowseTrackWriter] wired to the app database, read rules, album
/// grouping runner and background cloud cover import.
final browseTrackWriterProvider = Provider<BrowseTrackWriter>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final albumGrouping = ref.watch(albumGroupingRunnerProvider);
  final covers = ref.watch(subsonicCoverImportProvider);
  final webDavCovers = ref.watch(webDavBrowseCoverImportProvider);
  final lyricsMisses = ref.watch(cloudLyricsMissCacheProvider);
  final storageLookup = OneShotStorageLookup(ref);
  return BrowseTrackWriter(
    db,
    covers: covers,
    clientFor: (uid) async {
      final storage = await storageLookup.resolve(uid);
      return storage is SubsonicProvider ? storage.client : null;
    },
    webDavCovers: webDavCovers,
    webDavProviderFor: (uid) async {
      final storage = await storageLookup.resolve(uid);
      return storage is WebDavProvider ? storage : null;
    },
    onNoWebDavLrc: lyricsMisses.mark,
    onWebDavLrcUpdated: lyricsMisses.clearLocator,
    readRules: () => ref.read(currentReadRulesProvider),
    runLibraryPasses: (keys) => albumGrouping.run(baseTitleKeys: keys),
  );
});
