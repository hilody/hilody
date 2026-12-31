import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_cache/byte_ranges.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_entry_file.dart';

void main() {
  late Directory dir;
  const code = '0123456789abcdef0123456789abcdef';

  setUp(() async => dir = await Directory.systemTemp.createTemp('entry'));
  tearDown(() => dir.delete(recursive: true));

  test('what was written is read back', () async {
    final file = File('${dir.path}/a.json');
    await StreamEntryFile(
      code: code,
      info: const StreamEntryInfo(
        trackUid: 't',
        total: 100,
        format: 'mp3',
        etag: '"e"',
        revision: 'r',
        sizeBytes: 100,
        configSignature: 'c',
      ),
      ranges: ByteRanges([(0, 10), (50, 100)]),
    ).write(file);

    final read = StreamEntryFile.decode(await file.readAsBytes())!;
    expect(read.code, code);
    expect(read.ranges.ranges, [(0, 10), (50, 100)]);
    final i = read.info;
    expect([i.trackUid, i.total, i.format, i.etag], ['t', 100, 'mp3', '"e"']);
    expect([i.revision, i.sizeBytes, i.configSignature], ['r', 100, 'c']);
  });

  test('untrusted content is refused', () {
    Map<String, Object?> good() => {
      'v': 1,
      'code': code,
      'track': 't',
      'total': 100,
      'format': 'mp3',
      'etag': null,
      'revision': null,
      'size': null,
      'config': null,
      'ranges': [
        [0, 10],
      ],
    };
    StreamEntryFile? decode(Object? json) =>
        StreamEntryFile.decode(utf8.encode(jsonEncode(json)));

    expect(decode(good()), isNotNull);
    for (final (key, value) in <(String, Object?)>[
      ('v', 2),
      ('code', '../../x'),
      ('total', 0),
      ('total', '100'),
      ('track', null),
      ('ranges', <Object>[]),
      (
        'ranges',
        [
          [-1, 10],
        ],
      ),
      (
        'ranges',
        [
          [10, 10],
        ],
      ),
      (
        'ranges',
        [
          [0, 101],
        ],
      ),
      ('ranges', [1, 2]),
    ]) {
      expect(decode(good()..[key] = value), isNull, reason: '$key=$value');
    }
    expect(StreamEntryFile.decode(utf8.encode('{"v":1,')), isNull);
    expect(StreamEntryFile.decode([0xff, 0xfe]), isNull);
  });
}
