import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/cover_files.dart';
import 'package:kanaru/src/online/data/cache/cover_names.dart';
import 'package:kanaru/src/online/data/cache/disk_lru.dart';

import 'held_file_ops.dart';

void main() {
  late Directory tmp;
  late Directory root;
  late DiskLru lru;
  late HeldFileOps ops;
  var now = DateTime.utc(2026, 12, 7, 12);
  final grp = coverGroupName('install', null);
  final other = coverGroupName('install', 'install:2');
  String item(int n) => n.toRadixString(16).padLeft(64, '0');
  String key(int n) => 'ab/${n.toRadixString(16).padLeft(32, '0')}';

  DiskLru make({int cap = 1 << 20, int? sealedCap}) => DiskLru(
    root: root,
    capBytes: cap,
    sealedCapBytes: sealedCap,
    files: ops,
    now: () => now,
  );

  setUp(() {
    now = DateTime.utc(2026, 12, 7, 12);
    tmp = Directory.systemTemp.createTempSync('disk_lru_seal_test');
    root = Directory('${tmp.path}/online-covers');
    ops = HeldFileOps();
    lru = make();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// Writes a finished pair (thumb 50 bytes, full 100) in a temp folder of
  /// [g] and returns the arguments of its commit.
  Future<({String thumb, String full, Directory dir})> prepare(
    int n, {
    String? g,
    int ck = 0,
  }) async {
    final dir = (await lru.newTempDir(g ?? grp))!;
    final k = key(ck == 0 ? n : ck);
    final thumb = File('${dir.path}/${coverRelativePath(k, CoverSize.thumb)}')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(50, 1));
    final full = File('${dir.path}/${coverRelativePath(k, CoverSize.full)}')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(100, 2));
    return (thumb: thumb.path, full: full.path, dir: dir);
  }

  Future<LruHit?> commit(int n, {String? g, int ck = 0}) async {
    final p = await prepare(n, g: g, ck: ck);
    final hit = await lru.commit(
      group: g ?? grp,
      item: item(n),
      coverKey: key(ck == 0 ? n : ck),
      thumbSource: p.thumb,
      fullSource: p.full,
    );
    now = now.add(const Duration(seconds: 1));
    return hit;
  }

  List<String> filesOf(String g) {
    final dir = Directory('${root.path}/$g');
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync(followLinks: false))
        if (e is File) e.uri.pathSegments.last,
    ]..sort();
  }

  Set<String> itemsOf(String g) => {
    for (final n in filesOf(g)) parseCoverFileName(n)!.itemKey,
  };

  group('a commit that meets a seal', () {
    test('keeps the pairs already stored, on disk and found, and drops the '
        'late pair', () async {
      await commit(1);
      await commit(2);
      final late = await prepare(3);
      final reached = Completer<void>();
      final release = ops.gate();
      ops.before = (op, path) async {
        if (op == 'rename' &&
            path.contains(item(3)) &&
            path.contains('thumb')) {
          reached.complete();
          await release.passed;
        }
      };
      final pending = lru.commit(
        group: grp,
        item: item(3),
        coverKey: key(3),
        thumbSource: late.thumb,
        fullSource: late.full,
      );
      await reached.future;
      lru.seal(grp);
      release.open();

      expect(await pending, isNull);
      expect(itemsOf(grp), {item(1), item(2)});
      expect(filesOf(grp), hasLength(4));
      expect(await lru.lookup(grp, item(1)), isNotNull);
      expect(await lru.lookup(grp, item(2)), isNotNull);
      expect(await lru.lookup(grp, item(3)), isNull);
    });

    test('leaves the pair indexed for the same item and cover key', () async {
      await commit(1);
      final again = await prepare(1);
      final reached = Completer<void>();
      final release = ops.gate();
      ops.before = (op, path) async {
        if (op == 'rename' && path.contains('thumb')) {
          reached.complete();
          await release.passed;
        }
      };
      final pending = lru.commit(
        group: grp,
        item: item(1),
        coverKey: key(1),
        thumbSource: again.thumb,
        fullSource: again.full,
      );
      await reached.future;
      lru.seal(grp);
      release.open();

      expect(await pending, isNull);
      expect(filesOf(grp), hasLength(2));
      expect(await lru.lookup(grp, item(1)), isNotNull);
    });

    test(
      'a purge that lands during a commit leaves nothing of it behind',
      () async {
        await commit(1);
        final late = await prepare(2);
        final reached = Completer<void>();
        final release = ops.gate();
        ops.before = (op, path) async {
          if (op == 'rename' && path.contains('thumb')) {
            reached.complete();
            await release.passed;
          }
        };
        final pending = lru.commit(
          group: grp,
          item: item(2),
          coverKey: key(2),
          thumbSource: late.thumb,
          fullSource: late.full,
        );
        await reached.future;
        release.open();
        await lru.purgeGroup(grp);
        expect(await pending, isNull);
        expect(Directory('${root.path}/$grp').existsSync(), isFalse);
      },
    );
  });

  test(
    'a rename that fails leaves the indexed pair of that item alone',
    () async {
      await commit(1);
      final again = await prepare(1);
      ops.failRename = (target) => target.contains('thumb');
      final hit = await lru.commit(
        group: grp,
        item: item(1),
        coverKey: key(1),
        thumbSource: again.thumb,
        fullSource: again.full,
      );
      ops.failRename = null;

      expect(hit, isNull);
      expect(filesOf(grp), hasLength(2));
      expect(await lru.lookup(grp, item(1)), isNotNull);
    },
  );

  test('a rename that fails removes the file it already moved', () async {
    await commit(1);
    final p = await prepare(2);
    ops.failRename = (target) => target.contains('thumb');
    final hit = await lru.commit(
      group: grp,
      item: item(2),
      coverKey: key(2),
      thumbSource: p.thumb,
      fullSource: p.full,
    );
    ops.failRename = null;

    expect(hit, isNull);
    expect(itemsOf(grp), {item(1)});
  });

  group('sealed folder', () {
    test(
      'reads go on, nothing new goes in, reopening allows it again',
      () async {
        await commit(1);
        lru.seal(grp);

        expect(await lru.lookup(grp, item(1)), isNotNull);
        expect(await lru.newTempDir(grp), isNull);
        lru.reopen(grp);
        expect(await commit(2), isNotNull);
        expect(itemsOf(grp), {item(1), item(2)});
      },
    );

    test('a dead folder is open again after reopen', () async {
      await commit(1);
      await lru.purgeGroup(grp);
      expect(await lru.newTempDir(grp), isNull);

      lru.reopen(grp);
      expect(await commit(2), isNotNull);
      expect(await lru.lookup(grp, item(2)), isNotNull);
    });
  });

  group('trim', () {
    test('deletes the pairs nothing keeps and indexes the rest', () async {
      await commit(1);
      await commit(2);
      await commit(3);
      lru.seal(grp);

      final done = await lru.trim(grp, {item(2)}, () async => false);

      expect(done, isTrue);
      expect(itemsOf(grp), {item(2)});
      expect(lru.totalBytes, 150);
      expect(await lru.lookup(grp, item(2)), isNotNull);
    });

    test('purges the folder when nothing is kept', () async {
      await commit(1);
      lru.seal(grp);

      expect(await lru.trim(grp, {}, () async => false), isTrue);

      expect(Directory('${root.path}/$grp').existsSync(), isFalse);
      expect(lru.totalBytes, 0);
    });

    test('stops where it is told to, deleting nothing more', () async {
      await commit(1);
      await commit(2);
      await commit(3);
      lru.seal(grp);
      var asked = 0;

      final done = await lru.trim(grp, {}, () async => ++asked > 1);

      expect(done, isFalse);
      expect(itemsOf(grp), hasLength(2));
      expect(Directory('${root.path}/$grp').existsSync(), isTrue);
    });
  });

  group('caps', () {
    test(
      'pairs of a sealed folder that is not trimmed yet are not evicted',
      () async {
        lru = make(cap: 1000, sealedCap: 200);
        for (final n in [1, 2, 3]) {
          await commit(n);
        }
        lru.seal(grp);

        await commit(4, g: other);

        expect(itemsOf(grp), {item(1), item(2), item(3)});
      },
    );

    test(
      'a trimmed sealed folder keeps to its own cap, a held pair stays',
      () async {
        lru = make(cap: 1000, sealedCap: 200);
        for (final n in [1, 2, 3]) {
          await commit(n);
        }
        lru.seal(grp);
        lru.hold(item(1));

        await lru.trim(grp, {item(1), item(2), item(3)}, () async => false);

        expect(itemsOf(grp), {item(1)});
      },
    );

    test(
      'sealed pairs do not count against the live cap, nor the reverse',
      () async {
        lru = make(cap: 300, sealedCap: 300);
        for (final n in [1, 2]) {
          await commit(n);
        }
        lru.seal(grp);
        await lru.trim(grp, {item(1), item(2)}, () async => false);

        await commit(3, g: other);
        await commit(4, g: other);

        expect(itemsOf(grp), {item(1), item(2)});
        expect(itemsOf(other), {item(3), item(4)});
        await commit(5, g: other);
        expect(itemsOf(grp), {item(1), item(2)});
        expect(itemsOf(other), hasLength(lessThan(3)));
      },
    );
  });
}
