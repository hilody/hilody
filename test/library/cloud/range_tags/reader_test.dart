import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/library/data/cloud/range_tags/folder_cover_pass.dart';
import 'package:hilody/src/library/data/cloud/range_tags/range_mirror.dart';
import 'package:hilody/src/library/data/cloud/range_tags/range_tag_reader.dart';
import 'package:hilody/src/library/data/cloud/webdav/webdav_sidecars.dart';
import 'package:hilody/src/storage/data/webdav/webdav_provider.dart';
import 'package:hilody/src/storage/domain/cloud/remote_entry.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';

import '../../../storage/webdav/server.dart';

void main() {
  late Directory cache;
  late WebDavProvider provider;
  late CancelToken cancel;
  late Uint8List bytes;
  late List<String> ranges;
  var images = 0;
  RemoteEntry track(String name) =>
      RemoteEntry(locator: 'A/$name', name: name, size: bytes.length);
  void cleaned() {
    expect(cache.listSync(recursive: true).whereType<File>(), isEmpty);
    expect(
      cache.listSync(recursive: true).where((e) => e.path.contains('batch-')),
      isEmpty,
    );
  }

  setUp(() async {
    cache = await Directory.systemTemp.createTemp('range-test-');
    addTearDown(() => cache.delete(recursive: true));
    cancel = CancelToken();
    bytes = Uint8List(250000)
      ..fillRange(0, 250000, 7)
      ..setAll(249990, 'LIST title'.codeUnits);
    ranges = [];
    images = 0;
    provider = WebDavProvider(
      await serve((req) async {
        final res = req.response;
        final key = req.uri.path;
        if (key.endsWith('.jpg')) {
          images++;
          res.add([1, 2, 3]);
        } else {
          expect(req.headers.value('accept-encoding'), 'identity');
          final header = req.headers.value('range')!;
          ranges.add(header);
          final ends = header.substring(6).split('-').map(int.parse).toList();
          final status = int.tryParse(
            key.split('/').last.split('.').first.replaceFirst('status', ''),
          );
          if (key.contains('status') && status != null) {
            res.statusCode = status;
          } else if (key.endsWith('ignored.wav')) {
            res.statusCode = 200;
          } else {
            res.statusCode = 206;
            res.headers.set(
              'content-range',
              key.endsWith('wrong.wav')
                  ? 'bytes 0-1/2'
                  : 'bytes ${ends.first}-${ends.last}/${bytes.length}',
            );
            res.add(bytes.sublist(ends.first, ends.last + 1));
          }
        }
        await res.close();
      }),
    );
  });
  test('mirrors only head and tail, decodes batches of sixteen and shares one sidecar', () async {
    final sidecars = WebDavSidecars()..add(track('cover.jpg'));
    var extracted = 0;
    final covers = FolderCoverPass(sidecars, (path, {required sidecars}) async {
      expect(sidecars, true);
      expect(await File('${File(path).parent.path}/cover.jpg').readAsBytes(), [
        1,
        2,
        3,
      ]);
      extracted++;
      return 'key';
    });
    final batches = <int>[];
    final reader = RangeTagReader<String>(provider, cache, '../uid', (
      paths,
    ) async {
      batches.add(paths.length);
      final result = <String, String>{};
      for (final path in paths) {
        expect(path, startsWith('${cache.path}/cloud-scan/'));
        final data = await File(path).readAsBytes();
        expect(data.length, bytes.length);
        expect(data[50000], 0);
        expect(data[0], 7);
        result[path] = String.fromCharCodes(data.sublist(249990));
      }
      return result;
    }, covers: covers);
    final result = await reader.read([
      for (var i = 0; i < 17; i++) track('$i.wav'),
    ], cancel: cancel);
    expect(result.tags['A/16.wav'], 'LIST title');
    expect(batches, [16, 1]);
    expect(ranges.where((r) => r == 'bytes=0-32767').length, 17);
    expect(ranges.where((r) => r == 'bytes=184464-249999').length, 17);
    expect(images, 1);
    expect(extracted, 1);
    expect(covers.keys['A'], 'key');
    cleaned();
  });
  test('embedded image fills only the skipped body once per folder', () async {
    bytes.setAll(0, [...'fLaC'.codeUnits, 134, 1, 134, 160]);
    final covers = FolderCoverPass(WebDavSidecars(), (
      path, {
      required sidecars,
    }) async {
      final data = await File(path).readAsBytes();
      expect(data[99999], 7);
      expect(data.length, 250000);
      return 'image';
    });
    final reader = RangeTagReader<int>(provider, cache, 'uid', (paths) async {
      expect((await File(paths.first).readAsBytes())[99999], 0);
      return {for (final p in paths) p: 1};
    }, covers: covers);
    await reader.read([track('1.flac'), track('2.flac')], cancel: cancel);
    expect(ranges.where((r) => r == 'bytes=32768-100007').length, 1);
    cleaned();
  });
  test('FLAC embedded picture over 32 KiB is fetched and wins even when cover.jpg exists', () async {
    final flacBytes = Uint8List(250000)
      ..setAll(0, [
        ...'fLaC'.codeUnits,
        134, // last metadata block + type 6 (PICTURE)
        1, 134, 160, // length = 100000 (bytes 8..100007)
        0, 0, 0, 3, // front cover
        0, 0, 0, 10, ...'image/jpeg'.codeUnits,
        0, 0, 0, 0, // description
        0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 24, 0, 0, 0, 0,
        0, 1, 134, 118, // data length
        0xFF, 0xD8, 0xFF, 0xE0, // JPEG SOI
      ])
      ..fillRange(54, 100008, 0x5A);
    final reqRanges = <String>[];
    var sidecarFetches = 0;
    final localProvider = WebDavProvider(
      await serve((req) async {
        final res = req.response;
        final key = req.uri.path;
        if (key.endsWith('.jpg')) {
          sidecarFetches++;
          res.add([0xFF, 0xD8, 0xFF, 0xD9]);
        } else {
          final header = req.headers.value('range')!;
          reqRanges.add(header);
          final ends = header.substring(6).split('-').map(int.parse).toList();
          res.statusCode = 206;
          res.headers.set(
            'content-range',
            'bytes ${ends.first}-${ends.last}/${flacBytes.length}',
          );
          res.add(flacBytes.sublist(ends.first, ends.last + 1));
        }
        await res.close();
      }),
    );
    final sidecars = WebDavSidecars()
      ..add(const RemoteEntry(locator: 'A/cover.jpg', name: 'cover.jpg'));
    final mirrorGapBytes = <int>[];
    final covers = FolderCoverPass(sidecars, (path, {required sidecars}) async {
      final data = await File(path).readAsBytes();
      mirrorGapBytes.addAll(data.sublist(32768, 32784));
      expect(data.sublist(32768, 100008), everyElement(0x5A));
      return 'embedded-art';
    });
    final reader = RangeTagReader<int>(
      localProvider,
      cache,
      'uid',
      (paths) async => {for (final p in paths) p: 1},
      covers: covers,
    );
    await reader.read([
      RemoteEntry(
        locator: 'A/track.flac',
        name: 'track.flac',
        size: flacBytes.length,
      ),
    ], cancel: cancel);
    expect(reqRanges, contains('bytes=32768-100007'));
    expect(mirrorGapBytes, List.filled(16, 0x5A));
    expect(sidecarFetches, 0);
    expect(covers.keys['A'], 'embedded-art');
    cleaned();
  });
  test('over-limit embedded picture never extracts from zero-filled mirror and uses sidecar or nothing', () async {
    final flacBytes = Uint8List(250000)
      ..setAll(0, [
        ...'fLaC'.codeUnits,
        134,
        1, 134, 160, // 100000-byte PICTURE block
        0xFF, 0xD8, 0xFF, 0xE0,
      ])
      ..fillRange(12, 100008, 0x5A);
    final reqRanges = <String>[];
    final localProvider = WebDavProvider(
      await serve((req) async {
        final res = req.response;
        final key = req.uri.path;
        if (key.endsWith('.jpg')) {
          res.add([1, 2, 3, 4]);
        } else {
          final header = req.headers.value('range')!;
          reqRanges.add(header);
          final ends = header.substring(6).split('-').map(int.parse).toList();
          res.statusCode = 206;
          res.headers.set(
            'content-range',
            'bytes ${ends.first}-${ends.last}/${flacBytes.length}',
          );
          res.add(flacBytes.sublist(ends.first, ends.last + 1));
        }
        await res.close();
      }),
    );

    // With sidecar: uses sidecar without passing the zero-filled FLAC file.
    final sidecars = WebDavSidecars()
      ..add(const RemoteEntry(locator: 'A/cover.jpg', name: 'cover.jpg'));
    final seenPaths = <String>[];
    final coversWithSidecar = FolderCoverPass(sidecars, (
      path, {
      required sidecars,
    }) async {
      seenPaths.add(path);
      expect(sidecars, isTrue);
      expect(path.endsWith('.flac'), isFalse);
      expect(await File('${File(path).parent.path}/cover.jpg').readAsBytes(), [
        1,
        2,
        3,
        4,
      ]);
      return 'sidecar-art';
    }, limit: 50000);
    await RangeTagReader<int>(
      localProvider,
      cache,
      'uid',
      (paths) async => {for (final p in paths) p: 1},
      covers: coversWithSidecar,
    ).read([
      RemoteEntry(
        locator: 'A/big.flac',
        name: 'big.flac',
        size: flacBytes.length,
      ),
    ], cancel: cancel);
    expect(reqRanges, isNot(contains('bytes=32768-100007')));
    expect(seenPaths, hasLength(1));
    expect(coversWithSidecar.keys['A'], 'sidecar-art');

    // Without sidecar: never invokes extract on the zero-filled mirror.
    var extractCalls = 0;
    final coversNoSidecar = FolderCoverPass(WebDavSidecars(), (
      path, {
      required sidecars,
    }) async {
      extractCalls++;
      return 'should-not-happen';
    }, limit: 50000);
    await RangeTagReader<int>(
      localProvider,
      cache,
      'uid',
      (paths) async => {for (final p in paths) p: 1},
      covers: coversNoSidecar,
    ).read([
      RemoteEntry(
        locator: 'A/big.flac',
        name: 'big.flac',
        size: flacBytes.length,
      ),
    ], cancel: cancel);
    expect(extractCalls, 0);
    expect(coversNoSidecar.keys['A'], isNull);
    cleaned();
  });
  test('unusable embedded picture falls back to sidecar without re-reading the audio mirror', () async {
    final flacBytes = Uint8List(250000)
      ..setAll(0, [...'fLaC'.codeUnits, 134, 1, 134, 160])
      ..fillRange(8, 100008, 0x2A);
    final localProvider = WebDavProvider(
      await serve((req) async {
        final res = req.response;
        final key = req.uri.path;
        if (key.endsWith('.jpg')) {
          res.add([9, 8, 7]);
        } else {
          final header = req.headers.value('range')!;
          final ends = header.substring(6).split('-').map(int.parse).toList();
          res.statusCode = 206;
          res.headers.set(
            'content-range',
            'bytes ${ends.first}-${ends.last}/${flacBytes.length}',
          );
          res.add(flacBytes.sublist(ends.first, ends.last + 1));
        }
        await res.close();
      }),
    );
    final sidecars = WebDavSidecars()
      ..add(const RemoteEntry(locator: 'A/cover.jpg', name: 'cover.jpg'));
    final calls = <(String, bool)>[];
    final covers = FolderCoverPass(sidecars, (path, {required sidecars}) async {
      calls.add((path.split('/').last, sidecars));
      if (!sidecars) return null; // Embedded art unusable.
      expect(await File('${File(path).parent.path}/cover.jpg').readAsBytes(), [
        9,
        8,
        7,
      ]);
      return 'fallback-sidecar';
    });
    await RangeTagReader<int>(
      localProvider,
      cache,
      'uid',
      (paths) async => {for (final p in paths) p: 1},
      covers: covers,
    ).read([
      RemoteEntry(
        locator: 'A/bad-art.flac',
        name: 'bad-art.flac',
        size: flacBytes.length,
      ),
    ], cancel: cancel);
    expect(calls, [('bad-art.flac', false), ('__hilody_sidecar__.dff', true)]);
    expect(covers.keys['A'], 'fallback-sidecar');
    cleaned();
  });
  test('a 200 on an embedded picture gap isolates only that file', () async {
    final flacBytes = Uint8List(250000)
      ..fillRange(0, 250000, 7)
      ..setAll(0, [...'fLaC'.codeUnits, 134, 1, 134, 160]);
    final localProvider = WebDavProvider(
      await serve((req) async {
        final res = req.response;
        final key = req.uri.path;
        final header = req.headers.value('range')!;
        final ends = header.substring(6).split('-').map(int.parse).toList();
        if (key.endsWith('gap200.flac') && ends.first > 0) {
          res.statusCode = 200;
        } else {
          res.statusCode = 206;
          res.headers.set(
            'content-range',
            'bytes ${ends.first}-${ends.last}/${flacBytes.length}',
          );
          res.add(flacBytes.sublist(ends.first, ends.last + 1));
        }
        await res.close();
      }),
    );
    final covers = FolderCoverPass(
      WebDavSidecars(),
      (path, {required sidecars}) async => 'art',
    );
    final reader = RangeTagReader<int>(
      localProvider,
      cache,
      'uid',
      (paths) async => {for (final p in paths) p: 1},
      covers: covers,
    );
    final result = await reader.read([
      RemoteEntry(
        locator: 'A/gap200.flac',
        name: 'gap200.flac',
        size: flacBytes.length,
      ),
      RemoteEntry(
        locator: 'B/ok.flac',
        name: 'ok.flac',
        size: flacBytes.length,
      ),
    ], cancel: cancel);
    expect(result.failures['A/gap200.flac'], RangeTagFailure.noRange);
    expect(result.failures.containsKey('B/ok.flac'), isFalse);
    expect(result.tags['B/ok.flac'], 1);
    expect(covers.keys['B'], 'art');
    cleaned();
  });
  test('never decodes an ignored or mismatched range', () async {
    final reader = RangeTagReader<int>(
      provider,
      cache,
      'uid',
      (paths) async => fail('unexpected decode'),
    );
    final result = await reader.read([track('ignored.wav')], cancel: cancel);
    expect(result.failures['A/ignored.wav'], RangeTagFailure.noRange);
    await expectLater(
      reader.read([track('wrong.wav')], cancel: cancel),
      throwsA(isA<SourceError>()),
    );
    expect(ranges.length, 2);
    cleaned();
  });
  test('cleans files after cancellation or native failure', () async {
    for (final abort in [false, true]) {
      final reader = RangeTagReader<int>(provider, cache, 'uid', (paths) async {
        expect(File(paths.single).existsSync(), true);
        if (!abort) throw StateError('decode');
        cancel.cancel();
        return {};
      });
      await expectLater(
        reader.read([track('a.wav')], cancel: cancel),
        throwsA(
          abort
              ? isA<SourceError>().having(
                  (e) => e.kind,
                  'kind',
                  SourceErrorKind.cancelled,
                )
              : isA<StateError>(),
        ),
      );
      cleaned();
    }
  });
  test('a large m4a cover leaves the following title readable', () async {
    bytes = Uint8List(1048576)
      ..setAll(0, [
        0,
        16,
        0,
        0,
        ...'moov'.codeUnits,
        0,
        15,
        255,
        220,
        ...'covr'.codeUnits,
      ])
      ..setAll(1048572, 'Song'.codeUnits);
    final reader = RangeTagReader<String>(provider, cache, 'uid', (
      paths,
    ) async {
      final data = await File(paths.single).readAsBytes();
      return {paths.single: String.fromCharCodes(data.sublist(1048572))};
    });
    final result = await reader.read([track('a.m4a')], cancel: cancel);
    expect(result.tags['A/a.m4a'], 'Song');
    expect(ranges, ['bytes=0-32767', 'bytes=32768-1048575']);
  });
  test(
    'file errors spare peers and later batches while auth stops the pass',
    () async {
      final reader = RangeTagReader<int>(
        provider,
        cache,
        'uid',
        (paths) async => {for (final p in paths) p: 1},
      );
      final failed = [
        'status404.wav',
        'status403.wav',
        'status500.wav',
        'status503.wav',
        'wrong.wav',
      ];
      final result = await reader.read([
        track('first.wav'),
        for (final k in failed) track(k),
        for (var i = 0; i < 12; i++) track('$i.wav'),
      ], cancel: cancel);
      expect(result.tags.length, 13);
      expect(result.tags.keys, containsAll(['A/first.wav', 'A/11.wav']));
      expect(result.failures, {
        for (final k in failed)
          'A/$k': k == 'status404.wav'
              ? RangeTagFailure.notFound
              : RangeTagFailure.source,
      });
      await expectLater(
        reader.read([
          track('first.wav'),
          track('status401.wav'),
        ], cancel: cancel),
        throwsA(
          isA<SourceError>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.authFailed,
          ),
        ),
      );
      cleaned();
    },
  );
  test('rejects traversal basenames', () async {
    final mirror = await RangeMirror.create(cache, 'uid');
    try {
      for (final path in ['x/..', 'x/.', 'x/', '..\\escape.mp3']) {
        await expectLater(mirror.write(path, 1, []), throwsFormatException);
      }
    } finally {
      await mirror.close();
    }
  });
}
