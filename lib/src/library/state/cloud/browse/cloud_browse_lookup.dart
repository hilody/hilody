import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;

import '../../../../database/remote_library_folders.dart';
import '../../../../database/state/database_providers.dart';
import '../../../data/cloud/browse/account_browse_runner.dart';
import '../../../../extension/domain/cloud_source_block.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../data/cloud/cloud_accounts_query.dart';
import '../cloud_account_states_impl.dart';
import 'one_shot_storage_lookup.dart';

SourceError browseOperationError(Object error, String operation) {
  if (error is SourceError) return error;
  Logger('cloud.browse').warning('$operation failed (${error.runtimeType})');
  return const SourceError(SourceErrorKind.protocol);
}

/// Calls [retry] once the Pro lock of [kind] opens again, when [failed] became
/// true under it. What had failed before the lock is left to the user.
void retryAfterUnlock(
  Ref ref,
  String kind, {
  required bool Function() failed,
  required void Function() retry,
}) {
  var failedBefore = false;
  ref.listen(cloudSourceBlockProvider(kind), (previous, next) {
    if (next == CloudSourceBlock.locked) {
      failedBefore = failed();
    } else if (previous == CloudSourceBlock.locked && !failedBefore) {
      if (failed()) retry();
    }
  });
}

/// Runs [body] with the browse capability object (`LibraryCloudBrowse` and/or
/// `FolderCloudBrowse`) of [uid], resolved under [cancel], or with null if the
/// account does not support cloud browsing. The account's storage is borrowed
/// until [body] completes; the object must not be used after that.
typedef CloudBrowseLookup = Future<T> Function<T>(
  String uid,
  CancelToken cancel,
  Future<T> Function(Object? adapter) body,
);

/// The adapter of [uid] for one call of the account browse runner, borrowed
/// until that call has ended. With any other token: until [cancel] fires.
Future<A?> lendBrowseAdapter<A>(
  CloudBrowseLookup lookup,
  String uid,
  CancelToken cancel,
) {
  final lent = Completer<A?>();
  lookup<void>(uid, cancel, (adapter) {
    final ended = Completer<void>();
    void end() {
      if (!ended.isCompleted) ended.complete();
    }

    // A cancelled call may still be running.
    if (cancel is BrowseCallToken) {
      cancel.ended.then((_) => end());
    } else {
      cancel.listen(end);
    }
    lent.complete(adapter is A ? adapter : null);
    return ended.future;
  }).catchError((Object error, StackTrace stack) {
    if (!lent.isCompleted) lent.completeError(error, stack);
  });
  return lent.future;
}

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

/// Lends the browse capability adapter of an account, resolved via
/// `cloudStorageProvider(uid)` and the connections, mapping missing/removed
/// accounts at the lookup boundary to [SourceErrorKind.notFound].
final cloudBrowseLookupProvider = Provider<CloudBrowseLookup>((ref) {
  final storageLookup = OneShotStorageLookup(ref);
  return <T>(uid, cancel, body) => _withStorage(
    storageLookup,
    uid,
    cancel,
    (storage) => ref.read(cloudServicesProvider).connections.browse(storage),
    body,
  );
});

/// `StorageProvider.fetchCover` of one file of [uid].
typedef CloudFileCover = Future<Result<Uint8List?, SourceError>> Function(
  String uid,
  String locator,
  CancelToken cancel,
);

final cloudFileCoverProvider = Provider<CloudFileCover>((ref) {
  final storageLookup = OneShotStorageLookup(ref);
  return (uid, locator, cancel) => _withStorage(
    storageLookup,
    uid,
    cancel,
    (storage) => storage,
    (storage) => storage.fetchCover(locator, cancel: cancel),
  );
});

/// Borrows the storage of [uid] while [body] uses what [open] takes of it; a
/// missing or removed account is [SourceErrorKind.notFound].
Future<T> _withStorage<S, T>(
  OneShotStorageLookup storageLookup,
  String uid,
  CancelToken cancel,
  S Function(StorageProvider storage) open,
  Future<T> Function(S opened) body,
) async {
  var entered = false;
  try {
    return await storageLookup.use(uid, (storage) {
      final opened = open(storage);
      entered = true;
      return body(opened);
    }, cancel: cancel);
  } catch (error) {
    if (entered) rethrow;
    final unwrapped = error is ProviderException ? error.exception : error;
    if (unwrapped is SourceError) throw unwrapped;
    if (unwrapped is StateError) {
      throw const SourceError(SourceErrorKind.notFound);
    }
    rethrow;
  }
}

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
