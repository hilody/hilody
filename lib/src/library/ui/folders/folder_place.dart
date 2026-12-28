import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/browse/folder_tree.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/sort_arrange.dart';
import '../../domain/browse/sort_order.dart';
import '../../domain/browse/list_view_prefs.dart';
import '../../domain/browse/natural_compare.dart';
import '../../state/browse/folder_providers.dart';
import '../../../foundation/text/text_fold.dart';
import '../../../media/domain/library_keys.dart';
import 'folder_locations.dart';
import '../../../foundation/path/posix_path.dart';

/// What the Folders page shows for a [FolderLocation] and the folder trees.
sealed class FolderPlace {
  const FolderPlace();

  /// Where Back goes from here inside the tab; null at the top of the tab.
  FolderLocation? get parent;
}

/// There is no music folder (yet).
final class NoFoldersPlace extends FolderPlace {
  const NoFoldersPlace();

  @override
  FolderLocation? get parent => null;
}

/// The top with several music folders: one row per music folder.
final class RootsPlace extends FolderPlace {
  const RootsPlace(this.roots);

  final List<FolderRoot> roots;

  @override
  FolderLocation? get parent => null;
}

/// A folder of the tree view; [root] is the music folder it belongs to and
/// [multiRoot] whether the top is the list of music folders.
final class LevelPlace extends FolderPlace {
  const LevelPlace(this.root, this.node, {required this.multiRoot});

  final FolderRoot root;
  final FolderNode node;
  final bool multiRoot;

  String get sourceUid => root.source.sourceUid;

  @override
  FolderLocation? get parent {
    if (node.key == root.node.key) {
      return multiRoot ? FolderLocation.top : null;
    }
    return FolderLocation(sourceUid: sourceUid, key: folderKeyOf(node.key));
  }
}

/// The flat view: every folder that holds songs of its own.
final class FlatListPlace extends FolderPlace {
  const FlatListPlace(this.folders);

  final List<FlatFolder> folders;

  @override
  FolderLocation? get parent => null;
}

/// One folder opened from the flat list: its direct songs only.
final class FlatOpenPlace extends FolderPlace {
  const FlatOpenPlace(this.root, this.node);

  final FolderRoot root;
  final FolderNode node;

  @override
  FolderLocation? get parent => FolderLocation.flatList;
}

/// Where Back goes from [place]. What the tab opens with (the only music folder,
/// or the flat list in the flat [view]) is reached under the address of the
/// top, or the history holds it twice and one Back there changes nothing. A
/// page opened at that level itself ([entry]) returns to its own address, where
/// it leaves.
FolderLocation? backOf(
  FolderPlace place, {
  required FolderView view,
  required FolderLocation entry,
}) {
  final up = place.parent;
  if (up == null || up == entry) return up;
  final opensTab = switch (place) {
    LevelPlace(:final root, multiRoot: false) =>
      view == FolderView.tree && up.key == root.node.key,
    FlatOpenPlace() => view == FolderView.flat,
    _ => false,
  };
  return opensTab ? FolderLocation.top : up;
}

/// Resolves [location] against [roots]. A folder that is gone (excluded, or
/// rescanned away) opens its nearest existing ancestor; an unknown music
/// folder is the top. The top is the flat list when [location] or [view] say
/// so, the only music folder when there is one, else the list of them.
FolderPlace resolveFolderPlace(
  List<FolderRoot> roots,
  FolderLocation location,
  FolderView view,
) {
  if (roots.isEmpty) return const NoFoldersPlace();
  final uid = location.sourceUid;
  if (uid != null) {
    final root = rootForKey(
      roots.where((r) => r.source.sourceUid == uid),
      location.key,
    );
    if (root != null) {
      var key = location.key;
      var node = root.nodeAt(key);
      while (node == null && key.isNotEmpty) {
        key = folderKeyOf(key);
        node = root.nodeAt(key);
      }
      node ??= root.node;
      return location.flat
          ? FlatOpenPlace(root, node)
          : LevelPlace(root, node, multiRoot: roots.length > 1);
    }
  }
  if (location.flat || view == FolderView.flat) {
    return FlatListPlace(flatFolders(roots));
  }
  if (roots.length == 1) {
    return LevelPlace(roots.first, roots.first.node, multiRoot: false);
  }
  return RootsPlace(roots);
}

/// Key of [folderPlaceProvider]. [compact] does not change the place; it
/// keys the rows of a level (`levelRowsProvider`), which share this key.
typedef FolderPlaceKey = ({
  FolderLocation location,
  FolderView view,
  bool compact,
});

/// The place for a location in the live folder trees.
final folderPlaceProvider = Provider.autoDispose
    .family<AsyncValue<FolderPlace>, FolderPlaceKey>((ref, key) {
      return ref
          .watch(folderTreesProvider)
          .whenData(
            (roots) => resolveFolderPlace(roots, key.location, key.view),
          );
    });

/// A row of a level: a folder, or a chain of single-subfolder folders that
/// opens its last one. [target] is the folder the row opens.
class FolderRowItem {
  const FolderRowItem(this.chain);

  final List<FolderNode> chain;

  FolderNode get target => chain.last;

  /// Names of the chain joined with ` › `.
  String get label => chain.map((n) => n.name).join(' › ');
}

/// The sub-folders of [node] as rows: merged into chains when [compact], then
/// filtered by name and ordered by [sort] (name = natural order, or by the
/// number of songs below; ties keep name order).
List<FolderRowItem> levelRows(
  FolderNode node, {
  required bool compact,
  required SortOrder sort,
  required String filter,
}) {
  final match = foldedMatcher(filter);
  final rows = [
    for (final child in node.children)
      FolderRowItem(compact ? compactChain(child) : [child]),
  ].where((r) => match(r.label)).toList();
  return _ordered(
    rows,
    sort,
    name: (r) => r.label,
    songs: (r) => r.target.deepSongs,
  );
}

/// The folders of the flat view, filtered by name and the folders above, and
/// ordered by [sort] (by direct songs for the count).
List<FlatFolder> flatRows(
  List<FlatFolder> all, {
  required SortOrder sort,
  required String filter,
}) {
  final match = foldedMatcher(filter);
  final rows = [
    for (final f in all)
      if (match('${f.name} ${f.ancestors.join(' ')}')) f,
  ];
  return _ordered(rows, sort, name: (f) => f.name, songs: (f) => f.songCount);
}

List<T> _ordered<T>(
  List<T> rows,
  SortOrder sort, {
  required String Function(T) name,
  required int Function(T) songs,
}) {
  // Each name is folded and split once, not on every comparison.
  final keyed = [for (final r in rows) (naturalKeyOf(name(r)), r)]
    ..sort((a, b) => a.$1.compareTo(b.$1));
  final byName = [for (final e in keyed) e.$2];
  return arrangeByName(byName, sort, (r) => sortForm(name(r)), (spec) {
    if (spec.criterion != SortCriterion.trackCount) return (a, b) => 0;
    return (a, b) {
      final c = songs(a).compareTo(songs(b));
      return spec.descending ? -c : c;
    };
  });
}

/// Key of [flatRowsProvider].
typedef FlatRowsKey = ({FolderPlaceKey place, SortOrder sort, String filter});

/// The rows of the flat folder list, filtered and ordered once per place,
/// sort and filter, and shared by the list and the bar's count. Null when the
/// place is not the flat list.
final flatRowsProvider = Provider.autoDispose
    .family<List<FlatFolder>?, FlatRowsKey>((ref, key) {
      final place = ref.watch(folderPlaceProvider(key.place)).value;
      if (place is! FlatListPlace) return null;
      return flatRows(place.folders, sort: key.sort, filter: key.filter);
    });
