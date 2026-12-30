import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../../database/state/database_providers.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../../platform/state/network_cost_provider.dart';
import '../../../data/cloud/browse/account_browse_runner.dart';
import '../../../data/cloud/browse/browse_session_cache.dart';
import '../../../data/cloud/browse/folder_browse_service.dart';
import '../../../data/cloud/browse/library_browse_service.dart';
import '../cloud_account_states_impl.dart';
import 'cloud_browse_lookup.dart';
import 'viewed_cloud_account.dart';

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

AccountBrowseRunner _newRunner(Ref ref) {
  final auth = ref.watch(cloudBrowseAuthProvider);
  return AccountBrowseRunner(
    networkCost: () => ref.read(networkCostProvider).current,
    isNeedsLogin: auth.isNeedsLogin,
    reportAuthFailed: auth.reportAuthFailed,
    reportReachable: (uid) {
      if (ref.read(cloudSyncProvider.exists)) {
        ref.read(cloudSyncProvider).reportReachable(uid);
      }
    },
  );
}

/// One [AccountBrowseRunner] per cloud kind. Switching the viewed account
/// cancels in-flight calls for the previous account immediately.
// Not auto-disposed, and neither are the two services below: they hold which
// cached pages are valid, so a disposed service would ask the server again
// for every list, and show none while offline. One entry per kind.
final accountBrowseRunnerProvider =
    Provider.family<AccountBrowseRunner, String>((ref, kind) {
      final runner = _newRunner(ref);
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

/// The runner of one account, whichever account is viewed: what searches or
/// draws it moves nothing on the Cloud page.
final cloudAccountRunnerProvider = Provider.autoDispose
    .family<AccountBrowseRunner, String>((ref, uid) {
      final runner = _newRunner(ref)..setViewedAccount(uid);
      ref.listen(cloudAccountsProvider, (previous, next) {
        final accounts = next.value;
        if (accounts == null) return;
        if (_editedAccounts(previous?.value, accounts).contains(uid)) {
          ref.invalidate(cloudStorageProvider(uid));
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

/// A library browse service on [runner], disposed with [ref].
LibraryBrowseService newLibraryBrowseService(
  Ref ref,
  AccountBrowseRunner runner,
) {
  final cache = ref.watch(browseSessionCacheProvider);
  final lookup = ref.watch(cloudBrowseLookupProvider);
  final touch = ref.watch(cloudBrowseTouchProvider);
  final now = ref.watch(cloudBrowseClockProvider);
  final service = LibraryBrowseService(
    runner: runner,
    cache: cache,
    browseFor: (uid, cancel) =>
        lendBrowseAdapter<LibraryCloudBrowse>(lookup, uid, cancel),
    touch: touch,
    now: now,
  );
  ref.onDispose(service.dispose);
  return service;
}

/// Folders the sources have listed, shared by every folder service so that a
/// search of another account finds the songs known in them.
final folderListedProvider = Provider<Set<(String, String)>>((ref) {
  final listed = <(String, String)>{};
  retainBrowseAccounts(
    ref,
    (live) => listed.removeWhere((folder) => !live.contains(folder.$1)),
  );
  return listed;
});

/// A folder browse service of [kind] on [runner], disposed with [ref].
FolderBrowseService newFolderBrowseService(
  Ref ref,
  String kind,
  AccountBrowseRunner runner,
) {
  final cache = ref.watch(browseSessionCacheProvider);
  final db = ref.watch(appDatabaseProvider);
  final lookup = ref.watch(cloudBrowseLookupProvider);
  final liveKeys = ref.watch(liveLibraryFolderKeysProvider);
  final touch = ref.watch(cloudBrowseTouchProvider);
  final service = FolderBrowseService(
    runner: runner,
    cache: cache,
    db: db,
    browseFor: (uid, cancel) =>
        lendBrowseAdapter<FolderCloudBrowse>(lookup, uid, cancel),
    liveLibraryFolderKeys: liveKeys,
    touch: touch,
    songsDirectlyInFolder: ref.watch(songsDirectlyKindsProvider).contains(kind),
    rootIsLibrary: ref.watch(rootIsLibraryKindsProvider).contains(kind),
    listed: ref.watch(folderListedProvider),
  );
  ref.onDispose(service.dispose);
  return service;
}

/// Structured music-library browse service for [kind].
final libraryBrowseServiceProvider =
    Provider.family<LibraryBrowseService, String>(
      (ref, kind) => newLibraryBrowseService(
        ref,
        ref.watch(accountBrowseRunnerProvider(kind)),
      ),
    );

/// Hierarchical folder browse service for [kind].
final folderBrowseServiceProvider =
    Provider.family<FolderBrowseService, String>(
      (ref, kind) => newFolderBrowseService(
        ref,
        kind,
        ref.watch(accountBrowseRunnerProvider(kind)),
      ),
    );
