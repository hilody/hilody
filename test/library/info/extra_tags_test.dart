import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';

void main() {
  test('round trip keeps both fields and the version', () {
    final raw = encodeExtraTags(
      releaseDate: '2019-07-15',
      description: 'Live at home',
    );
    expect(jsonDecode(raw!), {
      'v': extraTagsVersion,
      'releaseDate': '2019-07-15',
      'description': 'Live at home',
    });
    expect(
      decodeExtraTags(raw),
      const ExtraTags(releaseDate: '2019-07-15', description: 'Live at home'),
    );
  });

  test('null keys are left out and nothing to store gives null', () {
    expect(jsonDecode(encodeExtraTags(description: 'x')!), {
      'v': extraTagsVersion,
      'description': 'x',
    });
    expect(encodeExtraTags(), isNull);
    expect(encodeExtraTags(releaseDate: '  ', description: ''), isNull);
  });

  test('broken or foreign input decodes to empty', () {
    for (final raw in [null, '', '{', 'nope', '[]', '"s"', '42', 'null']) {
      expect(decodeExtraTags(raw).isEmpty, isTrue, reason: '$raw');
    }
  });

  test('unknown keys and wrong types are ignored', () {
    final tags = decodeExtraTags(
      '{"v":9,"extra":1,"releaseDate":2019,"description":"ok"}',
    );
    expect(tags, const ExtraTags(description: 'ok'));
  });

  test('a long description is cut so the blob stays within 4 KB', () {
    final raw = encodeExtraTags(
      releaseDate: '2019',
      description: 'ế' * 5000, // 3 bytes per character
    )!;
    expect(utf8.encode(raw).length, lessThanOrEqualTo(4096));
    final tags = decodeExtraTags(raw);
    expect(tags.releaseDate, '2019');
    expect(tags.description, isNotEmpty);
    expect(tags.description!.replaceAll('ế', ''), isEmpty);
  });

  test('a surrogate pair is never split by the cut', () {
    final raw = encodeExtraTags(description: '😀' * 3000)!;
    expect(utf8.encode(raw).length, lessThanOrEqualTo(4096));
    expect(decodeExtraTags(raw).description, isNot(contains('�')));
  });

  test('a release date over 64 bytes is dropped, not cut', () {
    expect(encodeExtraTags(releaseDate: '2' * 65), isNull);
    final raw = encodeExtraTags(releaseDate: '2' * 65, description: 'x');
    expect(decodeExtraTags(raw), const ExtraTags(description: 'x'));
    expect(
      decodeExtraTags(encodeExtraTags(releaseDate: '2' * 64)).releaseDate,
      hasLength(64),
    );
  });

  test('a huge description retains its longest fitting prefix', () {
    final raw = encodeExtraTags(description: 'a' * 1000000)!;
    expect(utf8.encode(raw).length, 4096);
    final decoded = decodeExtraTags(raw);
    expect(decoded.description, 'a' * 4072);
  });

  test('description at exact 4096-byte boundary and 1 byte over', () {
    // '{"v":1,"description":""}' is 24 bytes -> 4072 ASCII bytes hits 4096.
    final exact = encodeExtraTags(description: 'b' * 4072)!;
    expect(utf8.encode(exact).length, 4096);
    expect(decodeExtraTags(exact).description, 'b' * 4072);

    final overByOne = encodeExtraTags(description: 'b' * 4073)!;
    expect(utf8.encode(overByOne).length, 4096);
    expect(decodeExtraTags(overByOne).description, 'b' * 4072);
  });

  test('escaped characters and emoji keep their longest fitting prefix', () {
    // Each '\u0001' encodes as 6 bytes ('\\u0001') in JSON: (4096 - 24) ~/ 6 = 678.
    final escaped = encodeExtraTags(description: '\u0001' * 1000)!;
    expect(utf8.encode(escaped).length, lessThanOrEqualTo(4096));
    expect(decodeExtraTags(escaped).description, '\u0001' * 678);

    // Each '😀' is 4 UTF-8 bytes: (4096 - 24) ~/ 4 = 1018.
    final emoji = encodeExtraTags(description: '😀' * 2000)!;
    expect(utf8.encode(emoji).length, 4096);
    final decoded = decodeExtraTags(emoji);
    expect(decoded.description, '😀' * 1018);
    expect(decoded.description, isNot(contains('\uFFFD')));
  });

  test('legacy v1 blobs without ReplayGain decode unchanged', () {
    final tags = decodeExtraTags(
      '{"v":1,"releaseDate":"2018-03","description":"Note"}',
    );
    expect(tags, const ExtraTags(releaseDate: '2018-03', description: 'Note'));
    expect(tags.rgTrackGain, isNull);
    expect(tags.rgTrackKind, isNull);
    expect(tags.rgTrackPeak, isNull);
    expect(tags.rgAlbumGain, isNull);
    expect(tags.rgAlbumKind, isNull);
    expect(tags.rgAlbumPeak, isNull);
  });

  test('ReplayGain round trip preserves gains, kinds, peaks and zero', () {
    final raw = encodeExtraTags(
      rgTrackGain: -7.214,
      rgTrackKind: ReplayGainKind.rg,
      rgTrackPeak: 0.988542,
      rgAlbumGain: -9.3789,
      rgAlbumKind: ReplayGainKind.r128,
      rgAlbumPeak: 0.991234,
    )!;
    expect(jsonDecode(raw), {
      'v': extraTagsVersion,
      'rgTrackGain': -7.21,
      'rgTrackKind': 'rg',
      'rgTrackPeak': 0.988542,
      'rgAlbumGain': -9.38,
      'rgAlbumKind': 'r128',
      'rgAlbumPeak': 0.991234,
    });
    expect(
      decodeExtraTags(raw),
      const ExtraTags(
        rgTrackGain: -7.21,
        rgTrackKind: ReplayGainKind.rg,
        rgTrackPeak: 0.988542,
        rgAlbumGain: -9.38,
        rgAlbumKind: ReplayGainKind.r128,
        rgAlbumPeak: 0.991234,
      ),
    );

    final zeroRaw = encodeExtraTags(
      rgTrackGain: -0.004,
      rgTrackKind: ReplayGainKind.rg,
    )!;
    final zero = decodeExtraTags(zeroRaw);
    expect(zero.rgTrackGain, 0.0);
    expect(zero.rgTrackGain!.isNegative, isFalse);
    expect(zero.rgTrackKind, ReplayGainKind.rg);
    expect(zero.isEmpty, isFalse);
  });

  test('ReplayGain handles peak-only, gain-only, invalid types and out-of-range', () {
    final peakOnly = encodeExtraTags(rgTrackPeak: 0.95)!;
    expect(jsonDecode(peakOnly), {'v': extraTagsVersion, 'rgTrackPeak': 0.95});
    expect(decodeExtraTags(peakOnly), const ExtraTags(rgTrackPeak: 0.95));

    // Invalid inputs on encode are dropped without throwing.
    expect(
      encodeExtraTags(
        rgTrackGain: 64.01,
        rgTrackKind: ReplayGainKind.rg,
        rgTrackPeak: 0.0,
        rgAlbumGain: double.nan,
        rgAlbumPeak: 10.01,
      ),
      isNull,
    );

    // Invalid types or out-of-range values on decode drop only those fields.
    final mixed = decodeExtraTags(
      jsonEncode({
        'v': 1,
        'rgTrackGain': '-7.21',
        'rgTrackKind': 'rg',
        'rgTrackPeak': -0.5,
        'rgAlbumGain': -6.83,
        'rgAlbumKind': 'r128',
        'rgAlbumPeak': 0.99,
      }),
    );
    expect(
      mixed,
      const ExtraTags(
        rgAlbumGain: -6.83,
        rgAlbumKind: ReplayGainKind.r128,
        rgAlbumPeak: 0.99,
      ),
    );

    // Unknown or non-string kind drops its paired gain rather than mislabeling.
    final badKind = decodeExtraTags(
      '{"v":1,"rgTrackGain":-7.21,"rgTrackKind":"unknown","rgAlbumGain":-6.83,"rgAlbumKind":123}',
    );
    expect(badKind.isEmpty, isTrue);

    // A blob near 4096 bytes with ReplayGain keeps all RG keys and trims description.
    final nearCap = encodeExtraTags(
      releaseDate: '2018-03',
      description: 'x' * 5000,
      rgTrackGain: -7.21,
      rgTrackKind: ReplayGainKind.rg,
      rgTrackPeak: 0.988542,
      rgAlbumGain: -6.83,
      rgAlbumKind: ReplayGainKind.rg,
      rgAlbumPeak: 0.991234,
    )!;
    expect(utf8.encode(nearCap).length, lessThanOrEqualTo(4096));
    final parsedNearCap = decodeExtraTags(nearCap);
    expect(parsedNearCap.releaseDate, '2018-03');
    expect(parsedNearCap.rgTrackGain, -7.21);
    expect(parsedNearCap.rgAlbumGain, -6.83);
    expect(parsedNearCap.description, isNotNull);
    expect(parsedNearCap.description!.length, greaterThan(3900));
  });

  group('updateExtraTagsReplayGain and replayGainEquals', () {
    test('updates only ReplayGain keys while preserving description and foreign keys', () {
      final base = jsonEncode({
        'v': extraTagsVersion,
        'description': 'Live in Tokyo',
        'releaseDate': '2020-05',
        'online': {
          'album': {'id': 'al-1', 'name': 'Live'},
        },
      });
      final added = updateExtraTagsReplayGain(
        base,
        rgTrackGain: -7.214,
        rgTrackPeak: 0.98,
        rgAlbumGain: -6.83,
      )!;
      expect(jsonDecode(added), {
        'v': extraTagsVersion,
        'description': 'Live in Tokyo',
        'releaseDate': '2020-05',
        'online': {
          'album': {'id': 'al-1', 'name': 'Live'},
        },
        'rgTrackGain': -7.21,
        'rgTrackKind': 'rg',
        'rgTrackPeak': 0.98,
        'rgAlbumGain': -6.83,
        'rgAlbumKind': 'rg',
      });
      expect(
        replayGainEquals(
          added,
          rgTrackGain: -7.21,
          rgTrackPeak: 0.98,
          rgAlbumGain: -6.83,
        ),
        isTrue,
      );
      expect(
        replayGainEquals(added, rgTrackGain: -7.21, rgTrackPeak: 0.98),
        isFalse,
      );

      // Clearing ReplayGain keeps all non-RG keys intact.
      final cleared = updateExtraTagsReplayGain(added)!;
      expect(jsonDecode(cleared), {
        'v': extraTagsVersion,
        'description': 'Live in Tokyo',
        'releaseDate': '2020-05',
        'online': {
          'album': {'id': 'al-1', 'name': 'Live'},
        },
      });
      expect(replayGainEquals(cleared), isTrue);
    });

    test('returns null when clearing ReplayGain leaves no remaining keys', () {
      final rgOnly = updateExtraTagsReplayGain(null, rgTrackGain: -8.0)!;
      expect(decodeExtraTags(rgOnly).rgTrackGain, -8.0);
      expect(updateExtraTagsReplayGain(rgOnly), isNull);
      expect(updateExtraTagsReplayGain(null), isNull);
    });

    test('re-applies the 4096-byte cap when adding ReplayGain', () {
      // Exact 4096-byte description blob: adding RG trims description to fit.
      final nearCap = encodeExtraTags(description: 'd' * 4072)!;
      expect(utf8.encode(nearCap).length, 4096);
      final withRg = updateExtraTagsReplayGain(
        nearCap,
        rgTrackGain: -7.21,
        rgTrackPeak: 0.98,
        rgAlbumGain: -6.83,
        rgAlbumPeak: 0.99,
      )!;
      expect(utf8.encode(withRg).length, lessThanOrEqualTo(4096));
      final decoded = decodeExtraTags(withRg);
      expect(decoded.rgTrackGain, -7.21);
      expect(decoded.rgAlbumGain, -6.83);
      expect(decoded.description, isNotNull);
      expect(decoded.description!.length, greaterThan(3900));

      // Non-description foreign key near cap: keeps existing key within 4096.
      final largeForeign = jsonEncode({
        'v': extraTagsVersion,
        'online': {'blob': 'x' * 4050},
      });
      expect(utf8.encode(largeForeign).length, lessThanOrEqualTo(4096));
      final kept = updateExtraTagsReplayGain(
        largeForeign,
        rgTrackGain: -7.21,
        rgAlbumGain: -6.83,
      )!;
      expect(utf8.encode(kept).length, lessThanOrEqualTo(4096));
      expect((jsonDecode(kept) as Map)['online'], {'blob': 'x' * 4050});
    });

    test('leaves unknown schema versions untouched', () {
      const future = '{"v":9,"description":"future"}';
      expect(updateExtraTagsReplayGain(future, rgTrackGain: -5.0), future);
    });
  });
}
