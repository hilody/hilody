import 'dart:convert';
import 'dart:io';

import '../../foundation/async/cancel_token.dart';
import '../../platform/data/atomic_file.dart';
import '../domain/romanizer.dart';
import 'dict_catalog_client.dart';

/// [cacheVersion] also tells one install of a [version] from the next, so what
/// was read with a damaged copy is not kept after it is downloaded again.
typedef InstalledDict = ({
  Directory dir,
  int size,
  String version,
  String cacheVersion,
});
typedef ReleaseDictionary = Future<void> Function(ReadingLang);
final _version = RegExp(r'^[a-f0-9]{8}$');

/// All mutations are serialized by the catalog. Version files are immutable,
/// including during repair of a load failure with the very same hash.
class DictStorage {
  DictStorage(Directory dataDir, this.release, {this.resume = _keepReleased})
    : root = Directory('${dataDir.path}/dicts');
  final Directory root;
  final ReleaseDictionary release;

  /// Ends a [release], once the files are settled (also when that failed).
  final void Function(ReadingLang) resume;
  static void _keepReleased(ReadingLang _) {}
  File get cache => File('${root.path}/dicts.json');
  final _archives = <String>{};
  int _attempts = 0;

  /// A ZIP path of its own per attempt, so a cancelled transfer that ends late
  /// cannot touch the file of the retry. [sweep] skips it until [discard].
  File newArchive(ReadingLang lang) {
    final file = File('${root.path}/download-${lang.name}-${_attempts++}.tmp');
    _archives.add(file.path);
    return file;
  }

  Future<void> discard(File archive) async {
    // Runs outside the queue: unmarked first, a running sweep would delete the
    // same file and fail.
    try {
      await _delete(archive);
    } finally {
      _archives.remove(archive.path);
    }
  }

  File _pointer(ReadingLang lang) => File('${root.path}/${lang.name}.json');
  File marker(Directory dir) => File('${dir.path}.loading');
  Directory destination(DictEntry entry) =>
      Directory('${root.path}/${entry.id}/${entry.sha256.substring(0, 8)}');

  InstalledDict? current(ReadingLang lang) {
    final installed = _pointed(lang);
    if (installed == null) return null;
    final dir = installed.dir;
    // A crash can interrupt a same-hash replacement between renames.
    final old = Directory('${dir.path}.old');
    if (!dir.existsSync() && old.existsSync()) old.renameSync(dir.path);
    return dir.existsSync() ? installed : null;
  }

  InstalledDict? _pointed(ReadingLang lang) {
    final file = _pointer(lang);
    if (!file.existsSync()) return null;
    try {
      // Bytes first: reading a non-UTF-8 file as a string throws an IO error,
      // which no repair could get past.
      final json = jsonDecode(utf8.decode(file.readAsBytesSync()));
      if (json case {
        'id': final String id,
        'version': final String version,
        'size': final int size,
      }) {
        if (validDictId(id) && _version.hasMatch(version)) {
          final dir = Directory('${root.path}/$id/$version');
          final installed = json['installed'];
          return (
            dir: dir,
            size: size,
            version: version,
            cacheVersion: installed == null ? version : '$version.$installed',
          );
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  Future<void> _delete(File file) async {
    if (await file.exists()) await file.delete();
  }

  /// The pointer goes first: a crash or disk error halfway then leaves an
  /// orphan for [sweep], never a pointer to a partial dictionary.
  Future<void> remove(ReadingLang lang) async {
    final installed = _pointed(lang);
    try {
      if (installed != null) await release(lang);
      await _delete(_pointer(lang));
      if (installed != null) {
        await _delete(marker(installed.dir));
        if (await installed.dir.exists()) {
          await installed.dir.delete(recursive: true);
        }
      }
    } finally {
      resume(lang);
    }
  }

  Future<void> publish(
    DictEntry entry,
    Directory staged,
    int size,
    CancelToken token,
  ) async {
    try {
      await _publish(entry, staged, size, token);
    } finally {
      resume(entry.language);
    }
  }

  Future<void> _publish(
    DictEntry entry,
    Directory staged,
    int size,
    CancelToken token,
  ) async {
    final dir = destination(entry);
    final old = Directory('${dir.path}.old');
    final replace = await dir.exists();
    if (token.isCancelled) return;
    if (replace) {
      await release(entry.language);
      if (token.isCancelled) return;
      await dir.rename(old.path);
    }
    // Before the new files appear: a read may load them at once, and its
    // marker must not be deleted. A replacement holds the reads back instead.
    if (!replace) await _delete(marker(dir));
    try {
      await staged.rename(dir.path);
      if (token.isCancelled) {
        await dir.rename(staged.path);
        if (replace) await old.rename(dir.path);
        return;
      }
      await writeFileAtomic(
        _pointer(entry.language),
        jsonEncode({
          'id': entry.id,
          'version': entry.sha256.substring(0, 8),
          'size': size,
          'installed': DateTime.now().microsecondsSinceEpoch,
        }),
      );
    } on Object {
      if (await dir.exists()) await dir.rename(staged.path);
      if (replace) await old.rename(dir.path);
      rethrow;
    }
    if (replace) {
      await _delete(marker(dir));
      await old.delete(recursive: true);
    }
  }

  Future<void> cleanTemps() async {
    for (final f in [
      cache,
      for (final lang in ReadingLang.values) _pointer(lang),
    ]) {
      await _delete(File('${f.path}.tmp'));
    }
  }

  /// A previous process may have stopped after extraction or pointer swap.
  /// For an orphan of unknown ownership, wait for both possible readers.
  Future<void> sweep() async {
    await root.create(recursive: true);
    await cleanTemps();
    final live = <String, ReadingLang>{};
    for (final lang in ReadingLang.values.where((l) => l.needsDictionary)) {
      final installed = current(lang);
      if (installed != null) live[installed.dir.path] = lang;
    }
    await for (final parent in root.list(followLinks: false)) {
      if (parent is File &&
          RegExp(r'/download[^/]*\.tmp$').hasMatch(parent.path) &&
          !_archives.contains(parent.path)) {
        await _delete(parent);
      }
      if (parent is! Directory) continue;
      await for (final item in parent.list(followLinks: false)) {
        final path = item.path;
        if (live.containsKey(path)) continue;
        if (item is File &&
            path.endsWith('.loading') &&
            !live.containsKey(path.substring(0, path.length - 8))) {
          await _delete(item);
        }
        if (item is! Directory) continue;
        if (path.endsWith('.tmp') || path.endsWith('.new')) {
          await item.delete(recursive: true);
          continue;
        }
        final version = item.uri.pathSegments
            .lastWhere((s) => s.isNotEmpty)
            .split('.')
            .first;
        if (!_version.hasMatch(version)) continue;
        final owners = live.entries
            .where((e) => Directory(e.key).parent.path == parent.path)
            .map((e) => e.value);
        final readers = owners.isEmpty
            ? [ReadingLang.ja, ReadingLang.zh]
            : owners.toList();
        try {
          for (final lang in readers) {
            await release(lang);
          }
          await item.delete(recursive: true);
        } finally {
          readers.forEach(resume);
        }
      }
    }
  }
}
