import '../cloud/song_folder.dart';
import '../music_folder.dart';
import 'natural_compare.dart';
import '../../../foundation/path/posix_path.dart';

/// A music file seen by the folder tree: its source, `/`-separated display path
/// relative to the source root, and cover key. A record, so a large list can
/// be sent to another isolate.
typedef FolderRow = ({int sourceId, String locator, String? coverKey});

/// One folder. [key] is the relative path without leading or trailing slash
/// (`''` = the music folder itself).
class FolderNode {
  FolderNode._({
    required this.key,
    required this.name,
    required this.directSongs,
    required this.directCoverKey,
  });

  final String key;
  final String name;

  /// Files directly in this folder.
  final int directSongs;

  /// Files in this folder and everything below it.
  int get deepSongs => _deepSongs;
  int _deepSongs = 0;

  /// Direct subfolders in natural name order.
  List<FolderNode> get children => _children;
  List<FolderNode> _children = const [];

  int get subfolders => _children.length;

  /// Cover held by most direct files, null when none has one.
  final String? directCoverKey;

  /// [directCoverKey], else the cover of the subfolder with most files that
  /// has one (ties: first in natural order).
  String? get coverKey => _coverKey;
  String? _coverKey;
}

sealed class FolderRootSource {
  const FolderRootSource();
  int get sourceId;
  String get sourceUid;
  String get folderKey;
  String get displayPath;
  String get name;
  MusicFolder? get local;
  String get accountName;

  /// `CloudSourceTraits.songsDirectlyInFolder` of the root's source.
  bool get songsDirectly => false;

  /// What the tree paths of this root start with.
  String get pathPrefix => displayPath;

  /// Whether "only the songs of folder [key]" still has to leave out locators
  /// with a further `/`: not under a folder that has no subfolders.
  bool directOnly(String key) => !(songsDirectly && key.isNotEmpty);
}

final class LocalFolderRoot extends FolderRootSource {
  const LocalFolderRoot(this.local);
  @override
  final MusicFolder local;
  @override
  int get sourceId => local.sourceId;
  @override
  String get sourceUid => local.sourceUid;
  @override
  String get folderKey => '';
  @override
  String get displayPath => '';
  @override
  String get name => local.name;
  @override
  String get accountName => local.name;
}

final class CloudFolderRoot extends FolderRootSource {
  const CloudFolderRoot({
    required this.sourceId,
    required this.sourceUid,
    required this.kind,
    required this.accountName,
    this.host = '',
    required this.folderKey,
    required this.displayPath,
    this.songsDirectly = false,
  });
  @override
  final bool songsDirectly;
  // The display path of such a root is a name, which may hold a `/`.
  @override
  String get pathPrefix => songsDirectly ? folderKey : displayPath;
  @override
  final int sourceId;
  @override
  final String sourceUid;
  final String kind;
  @override
  final String accountName;
  final String host;
  @override
  final String folderKey;
  @override
  final String displayPath;
  bool get isWholeAccount => folderKey.isEmpty || displayPath.isEmpty;
  String get folderName => isWholeAccount
      ? accountName
      : songsDirectly
      ? displayPath
      : displayPath.split('/').last;
  @override
  String get name => folderName;
  @override
  MusicFolder? get local => null;
}

FolderRoot? rootForKey(Iterable<FolderRoot> roots, String key) {
  FolderRoot? best;
  for (final root in roots) {
    final prefix = root.source.folderKey;
    if ((prefix.isEmpty || key == prefix || key.startsWith('$prefix/')) &&
        (best == null || prefix.length > best.source.folderKey.length)) {
      best = root;
    }
  }
  return best;
}

/// One music folder with its tree. [ambiguous]: another root has the same
/// name, so the UI shows where each one is.
class FolderRoot {
  FolderRoot({
    required this.source,
    required this.node,
    required this.ambiguous,
  });

  final FolderRootSource source;
  MusicFolder? get folder => source.local;
  String relativeKey(String key) => key == node.key
      ? ''
      : node.key.isEmpty
      ? key
      : key.substring(node.key.length + 1);
  String fullKey(String relative) => node.key.isEmpty
      ? relative
      : relative.isEmpty
      ? node.key
      : '${node.key}/$relative';
  final FolderNode node;
  final bool ambiguous;

  Map<String, FolderNode>? _byKey;

  /// The folder at [key] (full source key), or null when it is not in the
  /// tree (emptied or excluded since).
  FolderNode? nodeAt(String key) {
    final index = _byKey ??= _index(node);
    return index[key];
  }
}

Map<String, FolderNode> _index(FolderNode root) {
  final out = <String, FolderNode>{};
  void walk(FolderNode n) {
    out[n.key] = n;
    n.children.forEach(walk);
  }

  walk(root);
  return out;
}

/// `nodeAt` on a list of roots; null when [sourceId] has no root.
FolderNode? nodeAt(List<FolderRoot> roots, int sourceId, String key) {
  return rootForKey(
    roots.where((root) => root.source.sourceId == sourceId),
    key,
  )?.nodeAt(key);
}

/// Builds the tree of every root in [roots] from the present files [rows]
/// (rows of other sources are ignored). Roots keep their order.
List<FolderRoot> buildFolderTrees(
  List<MusicFolder> roots,
  List<FolderRow> rows,
) {
  return buildSourceTrees(roots.map(LocalFolderRoot.new).toList(), rows);
}

List<FolderRoot> buildSourceTrees(
  List<FolderRootSource> roots,
  List<FolderRow> rows,
) {
  final bySource = <int, Map<String, FolderRootSource>>{};
  final buckets = <FolderRootSource, List<FolderRow>>{};
  final nameCount = <String, int>{};
  for (final f in roots) {
    (bySource[f.sourceId] ??= {})[f.pathPrefix] = f;
    nameCount[f.name] = (nameCount[f.name] ?? 0) + 1;
  }
  for (final row in rows) {
    final paths = bySource[row.sourceId];
    if (paths == null || row.locator.isEmpty) continue;
    // The roots of one source share its kind.
    final placed = paths.values.first.songsDirectly
        ? (
            sourceId: row.sourceId,
            locator: songFolderOf(row.locator, directly: true).path,
            coverKey: row.coverKey,
          )
        : row;
    if (paths.length == 1 && paths.containsKey('')) {
      (buckets[paths['']!] ??= []).add(placed);
      continue;
    }
    // Walk up from the containing directory to find the longest root.
    var path = folderKeyOf(placed.locator);
    while (true) {
      final root = paths[path];
      if (root != null) {
        (buckets[root] ??= []).add(placed);
        break;
      }
      if (path.isEmpty) break;
      path = folderKeyOf(path);
    }
  }
  return [
    for (final f in roots)
      FolderRoot(
        source: f,
        node: _buildTree(f, buckets[f] ?? const []),
        ambiguous: nameCount[f.name]! > 1,
      ),
  ];
}

class _Dir {
  _Dir(this.key);
  final String key;
  int songs = 0;
  final covers = <String, int>{};
  final children = <_Dir>[];
}

FolderNode _buildTree(FolderRootSource source, List<FolderRow> rows) {
  final root = source.folderKey;
  final dirs = <String, _Dir>{root: _Dir(root)};
  final prefix = source.pathPrefix.isEmpty ? '' : '${source.pathPrefix}/';
  for (final r in rows) {
    final relative = r.locator.substring(prefix.length);
    final key = folderKeyOf(root.isEmpty ? relative : '$root/$relative');
    var d = dirs[key];
    if (d == null) {
      d = dirs[key] = _Dir(key);
      // Create the missing ancestors, linking each to its parent.
      var child = d;
      while (child.key.isNotEmpty) {
        final parentKey = folderKeyOf(child.key);
        final existing = dirs[parentKey];
        if (existing != null) {
          existing.children.add(child);
          break;
        }
        final parent = dirs[parentKey] = _Dir(parentKey);
        parent.children.add(child);
        child = parent;
      }
    }
    d.songs++;
    final cover = r.coverKey;
    if (cover != null) d.covers[cover] = (d.covers[cover] ?? 0) + 1;
  }
  return _finish(dirs[root]!, source.name);
}

/// Turns [dir] and everything below it into nodes; deep counts and covers
/// are computed bottom-up.
FolderNode _finish(_Dir d, String name) {
  final kids = [
    for (final c in d.children)
      _finish(c, c.key.substring(c.key.lastIndexOf('/') + 1)),
  ]..sort((a, b) => naturalCompare(a.name, b.name));
  final node = FolderNode._(
    key: d.key,
    name: name,
    directSongs: d.songs,
    directCoverKey: _topCover(d.covers),
  );
  node._children = kids;
  node._deepSongs = d.songs + kids.fold(0, (sum, k) => sum + k.deepSongs);
  var cover = node.directCoverKey;
  if (cover == null) {
    var best = 0;
    for (final k in kids) {
      if (k.coverKey != null && k.deepSongs > best) {
        best = k.deepSongs;
        cover = k.coverKey;
      }
    }
  }
  node._coverKey = cover;
  return node;
}

String? _topCover(Map<String, int> covers) {
  String? best;
  var count = 0;
  covers.forEach((cover, n) {
    // Ties: the smaller key, so the result does not depend on row order.
    if (n > count || (n == count && cover.compareTo(best!) < 0)) {
      best = cover;
      count = n;
    }
  });
  return best;
}

/// The chain a row shows for [child]: [child] and, while the last folder has
/// no files of its own and exactly one subfolder, that subfolder. The row
/// shows the names joined by ` › ` and opens the last one.
List<FolderNode> compactChain(FolderNode child) {
  final chain = [child];
  var last = child;
  while (last.directSongs == 0 && last.children.length == 1) {
    last = last.children.first;
    chain.add(last);
  }
  return chain;
}

/// A folder with files of its own, for the flat view. [ancestors] are the
/// names above it, starting with the music folder's name (or the account name
/// for a cloud folder root).
class FlatFolder {
  const FlatFolder({
    required this.root,
    required this.node,
    required this.ancestors,
  });

  final FolderRoot root;
  final FolderNode node;
  final List<String> ancestors;

  String get name => node.name;

  /// Files directly in the folder.
  int get songCount => node.directSongs;
}

/// Every folder with direct files, root included, per root in tree order.
List<FlatFolder> flatFolders(List<FolderRoot> roots) {
  final out = <FlatFolder>[];
  for (final root in roots) {
    void walk(FolderNode n, List<String> above) {
      if (n.directSongs > 0) {
        out.add(FlatFolder(root: root, node: n, ancestors: above));
      }
      final next = [...above, n.name];
      for (final c in n.children) {
        walk(c, next);
      }
    }

    final above = switch (root.source) {
      CloudFolderRoot(:final accountName, :final isWholeAccount)
          when !isWholeAccount =>
        [accountName],
      _ => const <String>[],
    };
    walk(root.node, above);
  }
  return out;
}
