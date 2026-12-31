import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/scan/cover_layout.dart';
import 'package:hilody/src/library/data/scan/extracted_cover_storage.dart';

import 'support/cover_fixtures.dart';
import 'support/scan_fixtures.dart';

void main() {
  late AppDatabase db;
  late Directory cache;
  late int cleared;
  final name = '0' * 32;

  setUp(() async {
    db = openLoggedDb(StatementLog());
    cache = makeCacheDir();
    cleared = 0;
    final sourceId = (await addScanFolder(db)).sourceId;
    await addManyTracks(db, sourceId, 3);
    await db.customStatement('UPDATE tracks SET cover_scan_version = 1');
    writeLayoutMarker(cache);
  });
  tearDown(() async {
    await db.close();
    cache.deleteSync(recursive: true);
  });

  File file(String path, [int bytes = 100]) => File('${cache.path}/$path')
    ..createSync(recursive: true)
    ..writeAsBytesSync(List.filled(bytes, 1));
  File marker() => File('${cache.path}/covers/.layout-v1');

  ExtractedCoverStorage storage({Future<void> Function(File)? delete}) =>
      ExtractedCoverStorage(
        cache.path,
        onCleared: () => cleared++,
        delete: delete,
      );

  test('measures and deletes the cover files, nothing else', () async {
    final covers = [
      file('covers/thumb/ab/$name.jpg'),
      file('covers/full/ab/$name.jpg', 300),
    ];
    final others = [
      file('covers/thumb/ab/note.txt'),
      file('covers/thumb/ab/.hilody-tmp-1'),
      file('online-covers/x.jpg'),
    ];
    final outside = file('outside/ab/$name.jpg');
    Link('${cache.path}/covers/thumb/cd')
        .createSync('${cache.path}/outside/ab');

    expect(await storage().sizeBytes(), 400);
    await storage().clear();

    expect(covers.map((f) => f.existsSync()), everyElement(isFalse));
    expect(others.map((f) => f.existsSync()), everyElement(isTrue));
    expect(outside.existsSync(), isTrue);
    expect(marker().existsSync(), isFalse);
    expect(await storage().sizeBytes(), 0);
    expect(cleared, 1);
  });

  test('the marker is gone before the first file, so an app closed there '
      'makes every cover again', () async {
    file('covers/thumb/ab/$name.jpg');
    bool? marked;
    await storage(
      delete: (f) async {
        marked = marker().existsSync();
        await f.delete();
      },
    ).clear();
    expect(marked, isFalse);
  });

  test('a scan between two deletions does not keep the marker', () async {
    file('covers/thumb/ab/$name.jpg');
    await storage(
      delete: (f) async {
        await ensureCoverLayout(db, cache.path);
        await db.customStatement('UPDATE tracks SET cover_scan_version = 1');
        await f.delete();
      },
    ).clear();
    expect((await ensureCoverLayout(db, cache.path)).rowsReset, 3);
  });

  test('a file that stays is reported after the others are gone', () async {
    final stuck = file('covers/thumb/ab/$name.jpg');
    final other = file('covers/full/ab/$name.jpg');
    await expectLater(
      storage(
        delete: (f) async => f.path == stuck.path
            ? throw FileSystemException('busy', f.path)
            : await f.delete(),
      ).clear(),
      throwsA(isA<FileSystemException>()),
    );
    expect(other.existsSync(), isFalse);
    expect(cleared, 1);
  });
}
