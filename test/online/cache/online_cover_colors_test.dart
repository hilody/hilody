import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/database/cover_colors_store.dart';
import 'package:kanaru/src/library/data/scan/native_cover_maker.dart';
import 'package:kanaru/src/library/domain/scan/cover_read.dart';
import 'package:kanaru/src/library/domain/scan/native_failure.dart';
import 'package:kanaru/src/media/domain/cover_colors.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/online/data/cache/online_cover_colors.dart';

import '../../database/support/test_db.dart';

const _key = 'ab/0123456789abcdef0123456789abcdef';
const _colors = CoverColors(
  seed: 0xFF112233,
  palette: [0xFF112233, 0xFF445566],
);
final _thumbBytes = List<int>.generate(40, (i) => i);

/// Stands in for the Rust colour call: records what it was given.
class _Maker implements CoverMaker {
  CoverColors? colors = _colors;
  NativeFailure? failure;
  bool throws = false;
  Completer<void>? hold;
  int calls = 0;

  /// Completes when a call has started (its scratch copy is in place).
  Completer<void> started = Completer<void>();
  String? cacheDir;
  List<int>? copied;
  bool? copyExistsAtCall;

  @override
  Future<List<CoverColorsRead>> colorsFor({
    required String cacheDir,
    required List<String> keys,
  }) async {
    calls++;
    if (!started.isCompleted) started.complete();
    this.cacheDir = cacheDir;
    final f = File('$cacheDir/covers/thumb/${keys.single}.jpg');
    copyExistsAtCall = f.existsSync();
    copied = copyExistsAtCall! ? f.readAsBytesSync() : null;
    await hold?.future;
    if (throws) throw StateError('native library missing');
    return [CoverColorsRead(key: keys.single, colors: colors, error: failure)];
  }

  @override
  Future<List<CoverRead>> extract({
    required String cacheDir,
    required List<({int trackId, String path})> items,
    required bool sidecars,
  }) => throw UnimplementedError();
}

void main() {
  late AppDatabase db;
  late Directory tmp;
  late Directory root;
  late _Maker maker;
  late File thumb;
  late RemoteCoverFiles files;
  var scratch = 0;

  OnlineCoverColors make({
    Duration timeout = const Duration(seconds: 5),
    int memory = 512,
  }) => OnlineCoverColors(
    db: db,
    maker: maker,
    timeout: timeout,
    memory: memory,
    now: () => 1000,
    newScratchDir: () =>
        Directory('${root.path}/.kanaru-tmp-${scratch++}')
            .create(recursive: true),
  );

  List<String> rootEntries() =>
      root.listSync().map((e) => e.path.split('/').last).toList();

  Future<({int seed, List<int> colors, int version})?> row() =>
      coverColorsFor(db, _key);

  setUp(() async {
    db = openTestDb();
    // The first query creates the schema; keep that out of the timeouts.
    await db.customSelect('SELECT 1').get();
    maker = _Maker();
    tmp = Directory.systemTemp.createTempSync('online_cover_colors');
    root = Directory('${tmp.path}/online-covers')..createSync();
    thumb = File('${tmp.path}/thumb.jpg')..writeAsBytesSync(_thumbBytes);
    files = RemoteCoverFiles(
      thumbPath: thumb.path,
      fullPath: '${tmp.path}/full.jpg',
      coverKey: _key,
    );
  });
  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  test('a current row is returned without a native call', () async {
    await upsertCoverColors(
      db,
      coverKey: _key,
      seed: 7,
      colors: [7, 8],
      version: coverColorsVersion,
      now: 1,
    );
    final got = await make().colorsOf(files);
    expect(got, const CoverColors(seed: 7, palette: [7, 8]));
    expect(maker.calls, 0);
  });

  test(
    'no row: the thumb is copied to the scanner layout and colours stored',
    () async {
      final got = await make().colorsOf(files);
      expect(got, _colors);
      expect(maker.calls, 1);
      expect(maker.cacheDir, startsWith(root.path));
      expect(maker.copyExistsAtCall, isTrue);
      expect(maker.copied, _thumbBytes);
      final stored = await row();
      expect(stored!.version, coverColorsVersion);
      expect(stored.seed, _colors.seed);
      expect(stored.colors, _colors.palette);
    },
  );

  test('a row of an older version is recomputed and replaced', () async {
    await upsertCoverColors(
      db,
      coverKey: _key,
      seed: 1,
      colors: [1],
      version: 0,
      now: 1,
    );
    expect(await make().colorsOf(files), _colors);
    expect(maker.calls, 1);
    expect((await row())!.version, coverColorsVersion);
  });

  test('a gray cover gives null and is not computed twice', () async {
    maker.colors = null;
    final c = make();
    expect(await c.colorsOf(files), isNull);
    expect(await c.colorsOf(files), isNull);
    expect(maker.calls, 1);
    expect(await row(), isNull);
  });

  test('an image the decoder refuses is remembered for the run', () async {
    maker.failure = const NativeFailure(kind: 'corrupt', transient: false);
    final c = make();
    expect(await c.colorsOf(files), isNull);
    expect(await c.colorsOf(files), isNull);
    expect(maker.calls, 1);
  });

  test(
    'a missing-file or transient failure is retried on the next call',
    () async {
      final c = make();
      maker.failure = const NativeFailure(kind: 'notFound', transient: false);
      expect(await c.colorsOf(files), isNull);
      maker.failure = const NativeFailure(kind: 'io', transient: true);
      expect(await c.colorsOf(files), isNull);
      maker.failure = null;
      expect(await c.colorsOf(files), _colors);
      expect(maker.calls, 3);
    },
  );

  test('a slow native call: caller gets null, late answer is stored, '
      'scratch folder stays until it ends, a second ask joins it', () async {
    maker.hold = Completer<void>();
    final c = make(timeout: const Duration(milliseconds: 200));
    final first = c.colorsOf(files);
    await maker.started.future;
    expect(await first, isNull);
    expect(rootEntries(), hasLength(1));
    expect(await c.colorsOf(files), isNull);
    expect(maker.calls, 1);
    maker.hold!.complete();
    for (var i = 0; i < 50 && rootEntries().isNotEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(rootEntries(), isEmpty);
    expect((await row())!.colors, _colors.palette);
    expect(await c.colorsOf(files), _colors);
    expect(maker.calls, 1);
  });

  test('a throwing native call gives null and the next call retries', () async {
    maker.throws = true;
    final c = make();
    expect(await c.colorsOf(files), isNull);
    expect(rootEntries(), isEmpty);
    maker.throws = false;
    expect(await c.colorsOf(files), _colors);
    expect(maker.calls, 2);
  });

  test('no key or a malformed key gives null and touches nothing', () async {
    final c = make();
    expect(
      await c.colorsOf(RemoteCoverFiles(thumbPath: thumb.path, fullPath: 'f')),
      isNull,
    );
    expect(
      await c.colorsOf(
        RemoteCoverFiles(
          thumbPath: thumb.path,
          fullPath: 'f',
          coverKey: '../../etc/passwd',
        ),
      ),
      isNull,
    );
    expect(maker.calls, 0);
    expect(rootEntries(), isEmpty);
  });

  test('concurrent asks for one key share one native call', () async {
    maker.hold = Completer<void>();
    final c = make();
    final other = RemoteCoverFiles(
      thumbPath: thumb.path,
      fullPath: 'other',
      coverKey: _key,
    );
    final a = c.colorsOf(files);
    final b = c.colorsOf(other);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    maker.hold!.complete();
    expect(await a, _colors);
    expect(await b, _colors);
    expect(maker.calls, 1);
  });

  test('no scratch folder is left after success or failure', () async {
    final c = make();
    await c.colorsOf(files);
    expect(rootEntries(), isEmpty);
    await db.customStatement('DELETE FROM cover_colors');
    maker.failure = const NativeFailure(kind: 'io', transient: true);
    await c.colorsOf(files);
    expect(rootEntries(), isEmpty);
  });

  test('stored colours outlive the cached files', () async {
    final c = make();
    expect(await c.colorsOf(files), _colors);
    thumb.deleteSync();
    expect(await make().colorsOf(files), _colors);
    expect(maker.calls, 1);
  });

  test('a missing thumb with no row gives null and is retried later', () async {
    thumb.deleteSync();
    final c = make();
    expect(await c.colorsOf(files), isNull);
    expect(maker.calls, 0);
    thumb.writeAsBytesSync(_thumbBytes);
    expect(await c.colorsOf(files), _colors);
    expect(maker.calls, 1);
  });

  test(
    'native calls run one at a time across keys; a timed-out call keeps '
    'its place until it returns and the queued key is not remembered',
    () async {
      const keyB = 'cd/0123456789abcdef0123456789abcdef';
      final filesB = RemoteCoverFiles(
        thumbPath: thumb.path,
        fullPath: 'f',
        coverKey: keyB,
      );
      maker.hold = Completer<void>();
      final c = make(timeout: const Duration(milliseconds: 200));
      final a = c.colorsOf(files);
      await maker.started.future;
      expect(await a, isNull);
      expect(await c.colorsOf(filesB), isNull);
      expect(maker.calls, 1);
      maker.hold!.complete();
      maker.hold = null;
      for (var i = 0; i < 200 && maker.calls < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(maker.calls, 2);
      // B's late answer is stored without anyone waiting on it; once its row
      // is there, the next asks read rows and start no native call.
      for (var i = 0; i < 200 && await coverColorsFor(db, keyB) == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await coverColorsFor(db, keyB), isNotNull);
      expect(await c.colorsOf(filesB), _colors);
      expect(await c.colorsOf(files), _colors);
      expect(maker.calls, 2);
    },
  );

  test('two thumb paths of one key share one native call', () async {
    maker.hold = Completer<void>();
    final copy = File('${tmp.path}/thumb2.jpg')..writeAsBytesSync(_thumbBytes);
    final c = make();
    final a = c.colorsOf(files);
    final b = c.colorsOf(
      RemoteCoverFiles(thumbPath: copy.path, fullPath: 'f', coverKey: _key),
    );
    await maker.started.future;
    maker.hold!.complete();
    expect(await a, _colors);
    expect(await b, _colors);
    expect(maker.calls, 1);
  });

  test('the no-colour memory is bounded and drops the oldest key', () async {
    maker.colors = null;
    String k(int n) => 'ab/${n.toRadixString(16).padLeft(32, '0')}';
    RemoteCoverFiles f(int n) =>
        RemoteCoverFiles(thumbPath: thumb.path, fullPath: 'f', coverKey: k(n));
    final c = make(memory: 2);
    for (final n in [1, 2, 3]) {
      await c.colorsOf(f(n));
    }
    expect(maker.calls, 3);
    await c.colorsOf(f(3));
    await c.colorsOf(f(2));
    expect(maker.calls, 3);
    await c.colorsOf(f(1));
    expect(maker.calls, 4);
  });

  test('a failing colour write still returns the colours, stores no row and '
      'is retried', () async {
    await db.customStatement(
      "CREATE TRIGGER no_colours BEFORE INSERT ON cover_colors "
      "BEGIN SELECT RAISE(ABORT, 'x'); END",
    );
    final c = make();
    expect(await c.colorsOf(files), _colors);
    expect(await row(), isNull);
    expect(await c.colorsOf(files), _colors);
    expect(maker.calls, 2);
  });

  test(
    'a failing colour read still computes and returns the colours',
    () async {
      await db.customStatement('DROP TABLE cover_colors');
      final c = make();
      expect(await c.colorsOf(files), _colors);
      expect(await c.colorsOf(files), _colors);
      expect(maker.calls, 2);
    },
  );
}
