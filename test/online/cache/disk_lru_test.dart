import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/cover_files.dart';
import 'package:hilody/src/online/data/cache/cover_names.dart';
import 'package:hilody/src/online/data/cache/disk_lru.dart';

import '../../support/async_settle.dart';

void main() {
  late Directory tmp;
  late Directory root;
  late DiskLru lru;
  var now = DateTime.utc(2026, 12, 5, 12);
  final group = coverGroupName('install', 'install:1');
  final other = coverGroupName('install', 'install:2');
  String item(int n) => n.toRadixString(16).padLeft(64, '0');
  String key(int n) => 'ab/${n.toRadixString(16).padLeft(32, '0')}';

  DiskLru make({int cap = 1 << 20}) =>
      DiskLru(root: root, capBytes: cap, now: () => now);

  setUp(() {
    now = DateTime.utc(2026, 12, 5, 12);
    tmp = Directory.systemTemp.createTempSync('disk_lru_test');
    root = Directory('${tmp.path}/online-covers');
    lru = make();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// Writes a finished pair the way an import does and commits it. The
  /// thumb is 50 bytes, the full file 100.
  Future<LruHit?> put(int n, {String? g, int ck = 0, DiskLru? into}) async {
    final target = into ?? lru;
    final dir = await target.newTempDir(g ?? group);
    if (dir == null) return null;
    final k = key(ck == 0 ? n : ck);
    File('${dir.path}/${coverRelativePath(k, CoverSize.thumb)}')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(50, 1));
    File('${dir.path}/${coverRelativePath(k, CoverSize.full)}')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(100, 2));
    final hit = await target.commit(
      group: g ?? group,
      item: item(n),
      coverKey: k,
      thumbSource: '${dir.path}/${coverRelativePath(k, CoverSize.thumb)}',
      fullSource: '${dir.path}/${coverRelativePath(k, CoverSize.full)}',
    );
    await dir.delete(recursive: true).catchError((_) => dir);
    now = now.add(const Duration(seconds: 1));
    return hit;
  }

  List<String> filesOf(String g) =>
      Directory('${root.path}/$g')
          .listSync(followLinks: false)
          .map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last)
          .toList()
        ..sort();

  test(
    'a missing root is an empty cache and the first commit creates it',
    () async {
      await lru.scan();
      expect(lru.totalBytes, 0);
      expect(await lru.lookup(group, item(1)), isNull);
      expect(await put(1), isNotNull);
      expect(lru.totalBytes, 150);
    },
  );

  test(
    'a commit moves both files in and indexes them; no temp stays',
    () async {
      final hit = (await put(1))!;
      expect(File(hit.thumbPath).existsSync(), isTrue);
      expect(File(hit.fullPath).existsSync(), isTrue);
      expect(
        filesOf(group),
        [
          coverFileName(item(1), key(1), CoverSize.full),
          coverFileName(item(1), key(1), CoverSize.thumb),
        ]..sort(),
      );
      expect((await lru.lookup(group, item(1)))!.fullPath, hit.fullPath);
    },
  );

  test('a crash leftover is deleted on scan and never indexed', () async {
    final g = Directory('${root.path}/$group')..createSync(recursive: true);
    Directory('${g.path}/.hilody-tmp-dead/covers/full')
        .createSync(recursive: true);
    File('${g.path}/.hilody-tmp-dead/covers/full/x.jpg')
        .writeAsBytesSync([1, 2]);
    // Only the thumb of an item arrived.
    File('${g.path}/${coverFileName(item(5), key(5), CoverSize.thumb)}')
        .writeAsBytesSync([1]);
    // A whole pair that did land.
    for (final s in CoverSize.values) {
      File('${g.path}/${coverFileName(item(6), key(6), s)}')
          .writeAsBytesSync([1, 2, 3]);
    }
    Directory('${root.path}/.hilody-trash-1').createSync();
    Directory('${root.path}/not-a-group').createSync();
    File('${root.path}/stray.txt').writeAsBytesSync([1]);

    await lru.scan();

    expect(await lru.lookup(group, item(5)), isNull);
    expect(await lru.lookup(group, item(6)), isNotNull);
    expect(lru.totalBytes, 6);
    expect(filesOf(group), hasLength(2));
    expect(
      root.listSync().map(
        (e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last,
      ),
      [group],
    );
  });

  test(
    'eviction drops the least recently used pair down to 90 percent',
    () async {
      lru = make(cap: 400);
      await put(1);
      await put(2);
      await put(3); // 450 > 400: evict to <= 360
      expect(await lru.lookup(group, item(1)), isNull);
      expect(await lru.lookup(group, item(2)), isNotNull);
      expect(await lru.lookup(group, item(3)), isNotNull);
      expect(lru.totalBytes, 300);
      expect(filesOf(group), hasLength(4));
    },
  );

  test('a hit renews the pair, so another one is evicted first', () async {
    lru = make(cap: 400);
    await put(1);
    await put(2);
    await lru.lookup(group, item(1));
    now = now.add(const Duration(seconds: 1));
    await lru.lookup(group, item(1));
    await put(3);
    expect(await lru.lookup(group, item(2)), isNull);
    expect(await lru.lookup(group, item(1)), isNotNull);
  });

  test(
    'a held pair is never evicted, an unheld one goes after the release',
    () async {
      lru = make(cap: 400);
      final first = (await put(1))!;
      lru.hold(item(1));
      await put(2);
      await put(3);
      expect(File(first.fullPath).existsSync(), isTrue);
      expect(File(first.thumbPath).existsSync(), isTrue);
      expect(await lru.lookup(group, item(2)), isNull);
      lru.unhold(item(1));
      await put(4);
      expect(File(first.fullPath).existsSync(), isFalse);
      expect(lru.isHeld(item(1)), isFalse);
    },
  );

  test('clearing keeps the held pair and a running import', () async {
    final held = (await put(1))!;
    final dropped = (await put(2))!;
    final importing = (await lru.newTempDir(group))!;
    lru.hold(item(1));

    await lru.clearUnheld();

    expect(File(held.fullPath).existsSync(), isTrue);
    expect(File(held.thumbPath).existsSync(), isTrue);
    expect(File(dropped.fullPath).existsSync(), isFalse);
    expect(File(dropped.thumbPath).existsSync(), isFalse);
    expect(importing.existsSync(), isTrue);
    expect(lru.totalBytes, 150);
    expect(await lru.lookup(group, item(2)), isNull);
  });

  test('releasing held pairs evicts without another write', () async {
    lru = make(cap: 400);
    for (var n = 1; n <= 3; n++) {
      lru.hold(item(n));
    }
    final first = (await put(1))!;
    await put(2);
    await put(3); // 450 > 400, all held
    expect(lru.totalBytes, 450);

    lru.unhold(item(1));
    await until(() => !File(first.fullPath).existsSync());

    expect(lru.totalBytes, 300);
    expect(File(first.fullPath).existsSync(), isFalse);
  });

  test('two holds need two releases', () async {
    lru.hold(item(1));
    lru.hold(item(1));
    lru.unhold(item(1));
    expect(lru.isHeld(item(1)), isTrue);
    lru.unhold(item(1));
    expect(lru.isHeld(item(1)), isFalse);
  });

  test('a commit into a purged group fails and leaves no file', () async {
    await put(1);
    await lru.purgeGroup(group);
    expect(await put(2), isNull);
    expect(Directory('${root.path}/$group').existsSync(), isFalse);
    expect(lru.totalBytes, 0);
    expect(await lru.lookup(group, item(1)), isNull);
  });

  test('a purge that lands during the import makes the commit fail', () async {
    final dir = (await lru.newTempDir(group))!;
    final k = key(1);
    for (final s in CoverSize.values) {
      File('${dir.path}/${coverRelativePath(k, s)}')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
    }
    await lru.purgeGroup(group);
    final hit = await lru.commit(
      group: group,
      item: item(1),
      coverKey: k,
      thumbSource: '${dir.path}/${coverRelativePath(k, CoverSize.thumb)}',
      fullSource: '${dir.path}/${coverRelativePath(k, CoverSize.full)}',
    );
    expect(hit, isNull);
    expect(root.listSync(), isEmpty);
  });

  test('a commit whose source is missing fails cleanly', () async {
    final dir = (await lru.newTempDir(group))!;
    final hit = await lru.commit(
      group: group,
      item: item(1),
      coverKey: key(1),
      thumbSource: '${dir.path}/nope-thumb',
      fullSource: '${dir.path}/nope-full',
    );
    expect(hit, isNull);
    expect(lru.totalBytes, 0);
    expect(filesOf(group).where((n) => !n.startsWith('.')), isEmpty);
  });

  test('knownGroups lists the folders, and a purge removes one', () async {
    await put(1);
    await put(2, g: other);
    expect(await lru.knownGroups(), {group, other});
    await lru.purgeGroup(group);
    expect(Directory('${root.path}/$group').existsSync(), isFalse);
    expect(await lru.lookup(other, item(2)), isNotNull);
    expect(lru.totalBytes, 150);
  });

  test('a new image of the same item replaces the old files', () async {
    await put(1);
    await put(1, ck: 99);
    expect(lru.totalBytes, 150);
    expect(
      filesOf(group),
      [
        coverFileName(item(1), key(99), CoverSize.full),
        coverFileName(item(1), key(99), CoverSize.thumb),
      ]..sort(),
    );
  });

  test('a link in the root is removed, not followed', () async {
    final outside = Directory('${tmp.path}/outside')..createSync();
    final precious = File('${outside.path}/precious.txt')
      ..writeAsStringSync('keep');
    root.createSync(recursive: true);
    Link('${root.path}/$group').createSync(outside.path);
    Link('${root.path}/other-link').createSync(outside.path);

    await lru.scan();

    expect(precious.existsSync(), isTrue);
    expect(root.listSync(followLinks: false), isEmpty);
  });

  test('a link inside a group is removed, its target kept', () async {
    final precious = File('${tmp.path}/precious.txt')
      ..writeAsStringSync('keep');
    final g = Directory('${root.path}/$group')..createSync(recursive: true);
    Link('${g.path}/${coverFileName(item(1), key(1), CoverSize.thumb)}')
        .createSync(precious.path);

    await lru.scan();

    expect(precious.existsSync(), isTrue);
    expect(g.listSync(followLinks: false), isEmpty);
  });

  test('a link in place of a cover file is a miss', () async {
    final hit = (await put(1))!;
    final precious = File('${tmp.path}/precious.txt')
      ..writeAsStringSync('keep');
    File(hit.fullPath).deleteSync();
    Link(hit.fullPath).createSync(precious.path);

    expect(await lru.lookup(group, item(1)), isNull);
    expect(precious.existsSync(), isTrue);
    expect(lru.totalBytes, 0);
  });

  test('a hit touches the modification time', () async {
    final hit = (await put(1))!;
    final old = DateTime.utc(2020);
    await File(hit.fullPath).setLastModified(old);
    now = DateTime.utc(2026, 12, 5, 13);
    await lru.lookup(group, item(1));
    expect(File(hit.fullPath).lastModifiedSync().toUtc(), now);
  });

  test('a new instance reads sizes and order back from disk', () async {
    final first = (await put(1))!;
    final second = (await put(2))!;
    await File(first.fullPath).setLastModified(DateTime.utc(2026, 12, 5, 11));
    await File(second.fullPath)
        .setLastModified(DateTime.utc(2026, 12, 5, 11, 1));
    final again = make(cap: 350);
    await again.scan();
    expect(again.totalBytes, 300);
    final dir = (await again.newTempDir(group))!;
    for (final s in CoverSize.values) {
      File('${dir.path}/${coverRelativePath(key(3), s)}')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(s == CoverSize.thumb ? 50 : 100, 3));
    }
    await again.commit(
      group: group,
      item: item(3),
      coverKey: key(3),
      thumbSource: '${dir.path}/${coverRelativePath(key(3), CoverSize.thumb)}',
      fullSource: '${dir.path}/${coverRelativePath(key(3), CoverSize.full)}',
    );
    // Item 1 was written first, so it is the oldest on disk.
    expect(await again.lookup(group, item(1)), isNull);
    expect(await again.lookup(group, item(2)), isNotNull);
  });

  test('a commit and a later lookup return the stored key', () async {
    final committed = await put(1);
    expect(committed!.coverKey, key(1));
    expect((await lru.lookup(group, item(1)))!.coverKey, key(1));
    final fresh = make();
    expect((await fresh.lookup(group, item(1)))!.coverKey, key(1));
  });

  test('a recommitted item answers with its new key', () async {
    await put(1);
    final again = await put(1, ck: 9);
    expect(again!.coverKey, key(9));
    expect((await lru.lookup(group, item(1)))!.coverKey, key(9));
  });

  test(
    'a root scratch folder sits under the root, outside any group',
    () async {
      final dir = await lru.newRootTempDir();
      expect(dir.parent.path, root.path);
      expect(dir.path.split('/').last.startsWith(coverTempPrefix), isTrue);
      expect(await lru.knownGroups(), isEmpty);
      expect(dir.existsSync(), isTrue);
      await make().scan();
      expect(dir.existsSync(), isFalse);
    },
  );
}
