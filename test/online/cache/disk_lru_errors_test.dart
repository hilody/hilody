import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/cover_files.dart';
import 'package:kanaru/src/online/data/cache/cover_names.dart';
import 'package:kanaru/src/online/data/cache/disk_lru.dart';

import 'held_file_ops.dart';

/// An I/O error is never read as "nothing there": the files of a folder or a
/// pair that could not be read stay, and nothing is trimmed or purged.
void main() {
  late Directory tmp;
  late Directory root;
  late HeldFileOps ops;
  final grp = coverGroupName('install', null);
  String item(int n) => n.toRadixString(16).padLeft(64, '0');
  String key(int n) => 'ab/${n.toRadixString(16).padLeft(32, '0')}';

  DiskLru make() => DiskLru(root: root, capBytes: 1 << 20, files: ops);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('disk_lru_errors_test');
    root = Directory('${tmp.path}/online-covers');
    ops = HeldFileOps();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<void> put(DiskLru lru, int n) async {
    final dir = (await lru.newTempDir(grp))!;
    final k = key(n);
    final thumb = File('${dir.path}/${coverRelativePath(k, CoverSize.thumb)}')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(50, 1));
    final full = File('${dir.path}/${coverRelativePath(k, CoverSize.full)}')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(100, 2));
    await lru.commit(
      group: grp,
      item: item(n),
      coverKey: k,
      thumbSource: thumb.path,
      fullSource: full.path,
    );
  }

  int pairsOnDisk() =>
      Directory('${root.path}/$grp')
          .listSync()
          .whereType<File>()
          .where((f) => parseCoverFileName(f.uri.pathSegments.last) != null)
          .length;

  test('a folder that cannot be listed at the scan is left whole', () async {
    final first = make();
    await put(first, 1);
    ops.failList = (path) => path.endsWith(grp);
    final lru = make();
    lru.seal(grp);

    expect(await lru.trim(grp, {item(1)}, () async => false), isFalse);
    expect(await lru.trim(grp, {}, () async => false), isFalse);

    expect(lru.isUnreadable(grp), isTrue);
    expect(pairsOnDisk(), 2);
    expect(Directory('${root.path}/$grp').existsSync(), isTrue);
  });

  test('a root that cannot be listed leaves every folder alone', () async {
    await put(make(), 1);
    ops.failList = (path) => path == root.path;
    final lru = make();
    lru.seal(grp);

    expect(await lru.trim(grp, {}, () async => false), isFalse);
    expect(lru.isUnreadable(grp), isTrue);
    expect(pairsOnDisk(), 2);
  });

  test('a pair whose size cannot be read is not deleted', () async {
    await put(make(), 1);
    await put(make(), 2);
    ops.failLength = (path) => path.contains(item(1));
    final lru = make();
    lru.seal(grp);

    expect(await lru.lookup(grp, item(2)), isNotNull);
    expect(await lru.trim(grp, {item(2)}, () async => false), isFalse);

    expect(pairsOnDisk(), 4);
    expect(lru.isUnreadable(grp), isTrue);
  });

  test('a stat error in a lookup keeps the entry and the files', () async {
    final lru = make();
    await put(lru, 1);
    ops.failType = (path) => path.contains(item(1)) || path.endsWith(grp);

    expect(await lru.lookup(grp, item(1)), isNull);
    expect(pairsOnDisk(), 2);

    ops.failType = null;
    expect(await lru.lookup(grp, item(1)), isNotNull);
  });

  test('a file proven missing is dropped with its partner', () async {
    final lru = make();
    await put(lru, 1);
    final thumb = Directory('${root.path}/$grp')
        .listSync()
        .whereType<File>()
        .firstWhere((f) => f.path.contains('thumb'));
    thumb.deleteSync();

    expect(await lru.lookup(grp, item(1)), isNull);
    expect(pairsOnDisk(), 0);
  });

  test(
    'an empty index with kept items purges only after a clean listing',
    () async {
      final lru = make();
      await put(lru, 1);
      lru.seal(grp);
      await lru.trim(grp, {item(1)}, () async => false);
      await lru.purgeGroup(grp);
      lru.reopen(grp);
      // Nothing indexed, a row still wants an item: the folder is empty, so a
      // purge is harmless; a listing that fails proves nothing.
      lru.seal(grp);
      Directory('${root.path}/$grp').createSync();
      File(
        '${root.path}/$grp/${coverFileName(item(9), key(9), CoverSize.thumb)}',
      ).writeAsBytesSync([1]);
      ops.failList = (path) => path.endsWith(grp);

      expect(await lru.trim(grp, {item(7)}, () async => false), isTrue);

      expect(pairsOnDisk(), 1);
    },
  );

  test(
    'a stat error on the two files only keeps the pair, found next time',
    () async {
      final lru = make();
      await put(lru, 1);
      ops.failType = (path) => path.contains(item(1));

      expect(await lru.lookup(grp, item(1)), isNull);
      expect(pairsOnDisk(), 2);

      ops.failType = null;
      expect(await lru.lookup(grp, item(1)), isNotNull);
    },
  );

  test(
    'a folder that stats as missing is not purged on that word alone',
    () async {
      final lru = make();
      await put(lru, 1);
      lru.seal(grp);
      await lru.trim(grp, {item(1)}, () async => false);
      await lru.purgeGroup(grp);
      lru.reopen(grp);
      lru.seal(grp);
      Directory('${root.path}/$grp').createSync();
      File(
        '${root.path}/$grp/${coverFileName(item(9), key(9), CoverSize.thumb)}',
      ).writeAsBytesSync([1]);
      ops.failType = (path) => path.endsWith(grp);

      expect(await lru.trim(grp, {item(7)}, () async => false), isTrue);

      expect(pairsOnDisk(), 1);
    },
  );
}
