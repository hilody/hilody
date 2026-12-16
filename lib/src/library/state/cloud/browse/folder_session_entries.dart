import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/cloud/browse/browse_result.dart';
import '../cloud_account_states_impl.dart';

typedef _ParentListing = ({
  Map<String, BrowsedFolder> folders,
  Map<String, BrowsedFile> files,
});

/// Session-scoped store of folder entries already listed per account and
/// parent folder, used for local folder search when the server does not
/// support server-side search.
final class FolderSessionEntries {
  final _byAccount = <String, Map<String?, _ParentListing>>{};

  /// Replaces the recorded entries for `(uid, parentFolderId)` with [level],
  /// dropping entries removed on an authoritative listing (including cached
  /// child listings beneath removed subfolders).
  void replaceLevel(
    String uid,
    String? parentFolderId,
    FolderBrowseLevel level,
  ) {
    final parents = _byAccount.putIfAbsent(
      uid,
      () => <String?, _ParentListing>{},
    );
    final previous = parents[parentFolderId];
    if (previous != null) {
      final nextFolderIds = {
        for (final entry in level.folders) entry.folder.id,
      };
      final removed = <String>[
        for (final oldId in previous.folders.keys)
          if (!nextFolderIds.contains(oldId)) oldId,
      ];
      _pruneSubtrees(parents, removed);
    }
    parents[parentFolderId] = (
      folders: {for (final entry in level.folders) entry.folder.id: entry},
      files: {for (final entry in level.files) entry.item.locator: entry},
    );
  }

  /// Appends or updates entries of `(uid, parentFolderId)` without pruning
  /// previously accumulated entries from other pages.
  void appendPage(String uid, String? parentFolderId, FolderBrowseLevel level) {
    final parents = _byAccount.putIfAbsent(
      uid,
      () => <String?, _ParentListing>{},
    );
    final listing = parents.putIfAbsent(
      parentFolderId,
      () =>
          (folders: <String, BrowsedFolder>{}, files: <String, BrowsedFile>{}),
    );
    for (final entry in level.folders) {
      listing.folders[entry.folder.id] = entry;
    }
    for (final entry in level.files) {
      listing.files[entry.item.locator] = entry;
    }
  }

  void _pruneSubtrees(
    Map<String?, _ParentListing> parents,
    List<String> roots,
  ) {
    final queue = List<String>.of(roots);
    final visited = <String>{};
    while (queue.isNotEmpty) {
      final id = queue.removeLast();
      if (!visited.add(id)) continue;
      final removed = parents.remove(id);
      if (removed != null) {
        queue.addAll(removed.folders.keys);
      }
    }
  }

  Iterable<BrowsedFolder> foldersOf(String uid) sync* {
    final parents = _byAccount[uid];
    if (parents == null) return;
    for (final listing in parents.values) {
      yield* listing.folders.values;
    }
  }

  Iterable<BrowsedFile> filesOf(String uid) sync* {
    final parents = _byAccount[uid];
    if (parents == null) return;
    for (final listing in parents.values) {
      yield* listing.files.values;
    }
  }

  void clearAccount(String uid) {
    _byAccount.remove(uid);
  }

  void retainAccounts(Set<String> liveUids) {
    _byAccount.removeWhere((uid, _) => !liveUids.contains(uid));
  }

  void clear() {
    _byAccount.clear();
  }
}

/// Session-scoped registry of listed folder entries per account for local search.
final folderSessionEntriesProvider = Provider<FolderSessionEntries>((ref) {
  final entries = FolderSessionEntries();
  ref.listen(cloudAccountsProvider, (_, next) {
    final accounts = next.value;
    if (accounts == null) return;
    entries.retainAccounts({for (final a in accounts) a.uid});
  });
  ref.onDispose(entries.clear);
  return entries;
});
