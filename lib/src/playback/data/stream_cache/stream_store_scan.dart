import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'stream_entry_file.dart';

final _log = Logger('playback.stream_cache');

/// Folders the store owns. Anything else under the root is left alone.
final streamGroupPattern = RegExp(r'^(cloud|plugin)-[0-9a-f]{64}$');

final _jsonName = RegExp(r'^([0-9a-f]{64})\.json$');
final _ownName = RegExp(r'^([0-9a-f]{64})\.([0-9a-f]{32}\.(data|tmp)|json)$');

typedef ScannedCopy = ({
  String group,
  String item,
  StreamEntryFile entry,
  DateTime lastUsed,
});

/// Deletes [path] if it is a link, so nothing is ever read or written
/// through one. The target is not touched.
Future<void> removeLink(String path) async {
  if (await FileSystemEntity.isLink(path)) await Link(path).delete();
}

/// The group folders under [root]; links are not followed.
Future<List<Directory>> streamGroupFolders(Directory root) async => [
  await for (final e in root.list(followLinks: false))
    if (e is Directory && streamGroupPattern.hasMatch(p.basename(e.path))) e,
];

/// Reads the store and deletes what no crash-free run would have left: temp
/// files, data no JSON names, JSON whose data is missing or short, links.
Future<List<ScannedCopy>> scanStreamStore(Directory root) async {
  final found = <ScannedCopy>[];
  await for (final e in root.list(followLinks: false)) {
    if (e is Link && streamGroupPattern.hasMatch(p.basename(e.path))) {
      await removeLink(e.path);
    }
  }
  for (final dir in await streamGroupFolders(root)) {
    try {
      await _scanGroup(dir, found);
    } on FileSystemException catch (e) {
      // Nothing is proven about it, so nothing of it is deleted or used.
      _log.warning('stream cache scan failed: ${e.osError?.errorCode}');
    }
  }
  return found;
}

Future<void> _scanGroup(Directory dir, List<ScannedCopy> found) async {
  await removeLink(p.join(dir.path, '.group'));
  final own = <String, FileSystemEntity>{};
  await for (final e in dir.list(followLinks: false)) {
    final name = p.basename(e.path);
    if (_ownName.hasMatch(name) && e is! Directory) own[name] = e;
  }
  final keep = <String>{};
  final unreadable = <String>{};
  for (final MapEntry(key: name, value: file) in own.entries) {
    final item = _jsonName.firstMatch(name)?.group(1);
    if (item == null || file is! File) continue;
    try {
      final entry = StreamEntryFile.decode(await file.readAsBytes());
      if (entry == null) continue;
      final dataName = '$item.${entry.code}.data';
      final data = own[dataName];
      if (data is! File) continue;
      final stat = await data.stat();
      if (stat.size < entry.ranges.end) continue;
      keep.addAll([name, dataName]);
      found.add((
        group: p.basename(dir.path),
        item: item,
        entry: entry,
        lastUsed: stat.modified,
      ));
    } on FileSystemException catch (e) {
      _log.warning('stream cache entry unread: ${e.osError?.errorCode}');
      unreadable.add(item);
    }
  }
  for (final MapEntry(key: name, value: file) in own.entries) {
    if (keep.contains(name) || unreadable.contains(name.substring(0, 64))) {
      continue;
    }
    try {
      await file.delete();
    } on FileSystemException catch (e) {
      // The next scan tries again.
      _log.warning('stream cache sweep failed: ${e.osError?.errorCode}');
    }
  }
}
