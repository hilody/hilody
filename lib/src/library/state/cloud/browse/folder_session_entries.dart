import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/cloud/browse/browse_result.dart';
import '../cloud_account_states_impl.dart';

typedef _ParentListing = ({
  Map<String, BrowsedFolder> folders,
  Map<String, BrowsedFile> files,
});

typedef _FolderNode = ({String? parentId, String name});

/// One folder step in the user's navigation trail.
final class FolderTrailEntry {
  const FolderTrailEntry({required this.id, required this.name});

  final String id;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is FolderTrailEntry && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// Session-scoped store of folder entries already listed per account and
/// parent folder, used for local folder search when the server does not
/// support server-side search and for rebuilding walked folder trails across
/// account switches.
final class FolderSessionEntries {
  final _byAccount = <String, Map<String?, _ParentListing>>{};
  final _nodesByAccount = <String, Map<String, _FolderNode>>{};
  final _versions = <String, int>{};
  final _listeners = <void Function(String uid)>{};

  /// Monotonic listing version for [uid], incremented on every successful
  /// [replaceLevel] or [appendPage].
  int versionOf(String uid) => _versions[uid] ?? 0;

  /// Registers a callback fired whenever listed entries for an account change.
  /// Returns a disposer that removes the listener.
  void Function() addListener(void Function(String uid) listener) {
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void _notify(String uid) {
    _versions[uid] = (_versions[uid] ?? 0) + 1;
    for (final listener in List.of(_listeners)) {
      listener(uid);
    }
  }

  /// Replaces the recorded entries for `(uid, parentFolderId)` with [level],
  /// dropping entries removed on an authoritative listing (including cached
  /// child listings and ancestry metadata beneath removed subfolders).
  void replaceLevel(
    String uid,
    String? parentFolderId,
    FolderBrowseLevel level,
  ) {
    final parents = _byAccount.putIfAbsent(
      uid,
      () => <String?, _ParentListing>{},
    );
    final nodes = _nodesByAccount.putIfAbsent(
      uid,
      () => <String, _FolderNode>{},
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
      _pruneSubtrees(parents, nodes, removed, parentFolderId);
    }
    parents[parentFolderId] = (
      folders: {for (final entry in level.folders) entry.folder.id: entry},
      files: {for (final entry in level.files) entry.item.locator: entry},
    );
    for (final entry in level.folders) {
      nodes[entry.folder.id] = (
        parentId: parentFolderId,
        name: entry.folder.name,
      );
    }
    _notify(uid);
  }

  /// Appends or updates entries of `(uid, parentFolderId)` without pruning
  /// previously accumulated entries from other pages.
  void appendPage(String uid, String? parentFolderId, FolderBrowseLevel level) {
    final parents = _byAccount.putIfAbsent(
      uid,
      () => <String?, _ParentListing>{},
    );
    final nodes = _nodesByAccount.putIfAbsent(
      uid,
      () => <String, _FolderNode>{},
    );
    final listing = parents.putIfAbsent(
      parentFolderId,
      () =>
          (folders: <String, BrowsedFolder>{}, files: <String, BrowsedFile>{}),
    );
    for (final entry in level.folders) {
      listing.folders[entry.folder.id] = entry;
      nodes[entry.folder.id] = (
        parentId: parentFolderId,
        name: entry.folder.name,
      );
    }
    for (final entry in level.files) {
      listing.files[entry.item.locator] = entry;
    }
    _notify(uid);
  }

  void _pruneSubtrees(
    Map<String?, _ParentListing> parents,
    Map<String, _FolderNode> nodes,
    List<String> roots,
    String? rootParentId,
  ) {
    final queue = <({String id, String? parentId})>[
      for (final id in roots) (id: id, parentId: rootParentId),
    ];
    final visited = <String>{};
    while (queue.isNotEmpty) {
      final item = queue.removeLast();
      if (!visited.add(item.id)) continue;
      if (nodes[item.id]?.parentId == item.parentId) {
        nodes.remove(item.id);
      }
      final removed = parents.remove(item.id);
      if (removed != null) {
        for (final childId in removed.folders.keys) {
          queue.add((id: childId, parentId: item.id));
        }
      }
    }
  }

  /// Rebuilds the walked trail from account root to [folderId] (inclusive) for
  /// [uid], or null when [folderId] or any ancestor is unknown or was pruned.
  List<FolderTrailEntry>? trailFor(String uid, String folderId) {
    final nodes = _nodesByAccount[uid];
    if (nodes == null || !nodes.containsKey(folderId)) return null;
    final reversed = <FolderTrailEntry>[];
    final visited = <String>{};
    String? current = folderId;
    while (current != null) {
      if (!visited.add(current)) return null;
      final node = nodes[current];
      if (node == null) return null;
      reversed.add(FolderTrailEntry(id: current, name: node.name));
      current = node.parentId;
    }
    return List<FolderTrailEntry>.unmodifiable(reversed.reversed);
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
    _nodesByAccount.remove(uid);
    _versions.remove(uid);
  }

  void retainAccounts(Set<String> liveUids) {
    _byAccount.removeWhere((uid, _) => !liveUids.contains(uid));
    _nodesByAccount.removeWhere((uid, _) => !liveUids.contains(uid));
    _versions.removeWhere((uid, _) => !liveUids.contains(uid));
  }

  void clear() {
    _byAccount.clear();
    _nodesByAccount.clear();
    _versions.clear();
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
