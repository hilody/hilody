import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_refusal.dart';
import 'package:kanaru/src/online/data/proxy/hls/fmp4_init_check.dart';

import 'support/fmp4_builder.dart';

Matcher refusedWith(FlatRefusalKind kind) =>
    throwsA(isA<FlatRefusal>().having((e) => e.kind, 'kind', kind));
final invalid = refusedWith(FlatRefusalKind.invalid);
final unsupported = refusedWith(FlatRefusalKind.unsupportedCodec);

void main() {
  test('SoundCloud-like init: 44.1 kHz stereo, empty edts', () {
    final init = buildInit();
    final f = checkInit(init);
    expect(
      (f.trackId, f.timescale, f.sampleRate, f.channels),
      (1, 44100, 44100, 2),
    );
    expect(f.header, init);
    expect(f.topLevelTypes, ['ftyp', 'moov']);
  });

  test('Niconico-like init: elst media time 2048, 64-bit tkhd', () {
    final f = checkInit(
      buildInit(
        trackId: 3,
        elstMediaTime: 2048,
        tkhdV1: true,
        sampleRate: 22050, // only ASC index 3 (48 kHz) can give 48 000
        rateIndex: 3,
      ),
    );
    expect((f.trackId, f.sampleRate), (3, 48000));
  });

  test('explicit 24-bit rate is read', () {
    // The other rates are lower, so only the explicit field can give 48 000.
    expect(
      checkInit(buildInit(explicitRate: 48000, sampleRate: 22050)).sampleRate,
      48000,
    );
  });

  test('free, skip, udta and meta at top level pass and leave the header', () {
    final plain = buildInit();
    final init = buildInit(
      beforeMoov: [
        box('free', [1, 2]),
        box('skip'),
      ],
      afterMoov: [
        box('udta', [3]),
        box('meta', [4, 5]),
      ],
    );
    final f = checkInit(init);
    expect(f.header, plain);
    expect(f.topLevelTypes, ['ftyp', 'free', 'skip', 'moov', 'udta', 'meta']);
  });

  test('top level rules refuse', () {
    expect(() => checkInit(buildInit(ftypFirst: false)), invalid);
    expect(() => checkInit(buildInit(moovCount: 2)), invalid);
    expect(() => checkInit(buildInit(moovCount: 0)), invalid);
    for (final t in ['uuid', 'moof', 'mdat', 'sidx', 'styp', 'mfra', 'zzzz']) {
      expect(
        () => checkInit(buildInit(afterMoov: [box(t)])),
        invalid,
        reason: t,
      );
    }
    expect(() => checkInit(Uint8List(0)), invalid);
  });

  test('track rules refuse', () {
    expect(() => checkInit(buildInit(traks: 2)), invalid);
    expect(() => checkInit(buildInit(mvex: false)), invalid);
    expect(() => checkInit(buildInit(externalDref: true)), invalid);
    expect(() => checkInit(buildInit(handler: 'vide')), unsupported);
    expect(() => checkInit(buildInit(codec: 'Opus')), unsupported);
    expect(() => checkInit(buildInit(codec: 'fLaC')), unsupported);
    expect(() => checkInit(buildInit(truncateEsds: 10)), invalid);
    for (final oti in [0x69, 0x6b, 0x65, 0x41, 0]) {
      expect(() => checkInit(buildInit(oti: oti)), unsupported, reason: '$oti');
    }
    expect(() => checkInit(buildInit(mdhdTimescale: 0)), invalid);
  });

  test('MPEG-4 and MPEG-2 AAC object type indications are accepted', () {
    for (final oti in [0x40, 0x66, 0x67, 0x68]) {
      expect(checkInit(buildInit(oti: oti)).sampleRate, 44100, reason: '$oti');
    }
    // The SSR OTI is accepted; an SSR AudioSpecificConfig is not.
    expect(checkInit(buildInit(oti: 0x68, aot: 2)).channels, 2);
    for (final oti in [0x40, 0x68]) {
      expect(() => checkInit(buildInit(oti: oti, aot: 3)), unsupported);
    }
    // The AudioSpecificConfig rules still apply under an MPEG-2 OTI.
    expect(() => checkInit(buildInit(oti: 0x67, aot: 23)), unsupported);
  });

  test('AudioSpecificConfig rules refuse', () {
    expect(() => checkInit(buildInit(aot: 23)), unsupported);
    expect(() => checkInit(buildInit(aot: 39)), unsupported); // escape: 32 + 7
    expect(() => checkInit(buildInit(channelConfig: 0)), unsupported);
    expect(() => checkInit(buildInit(channelConfig: 8)), unsupported);
    expect(
      () => checkInit(buildInit(channels: 2, mp4aChannels: 9)),
      unsupported,
    );
    expect(
      () => checkInit(buildInit(explicitRate: 4000, sampleRate: 4000)),
      unsupported,
    );
    expect(() => checkInit(buildInit(rateIndex: 13)), invalid);
    expect(() => checkInit(buildInit(asc: [0x12])), invalid);
  });

  test(
    'explicit SBR sync extension is read, with and without extensionFlag',
    () {
      for (final extFlag in [false, true]) {
        final asc = buildAsc(
          rateIndex: 7, // 22 050 core
          syncSbrRateIndex: 4, // 44 100 extension
          extensionFlag: extFlag,
        );
        final f = checkInit(buildInit(asc: asc, sampleRate: 22050));
        expect(f.sampleRate, 44100, reason: 'extensionFlag=$extFlag');
      }
    },
  );

  test('non-empty sample tables refuse', () {
    expect(() => checkInit(buildInit(sampleCount: 1)), invalid);
    expect(() => checkInit(buildInit(chunkCount: 1)), invalid);
  });

  test('a playlist marker in moov refuses', () {
    expect(
      () =>
          checkInit(buildInit(moovExtra: [box('udta', '#EXTM3U\n'.codeUnits)])),
      refusedWith(FlatRefusalKind.playlistMarker),
    );
  });

  test('a truncated hdlr refuses as invalid', () {
    expect(() => checkInit(buildInit(shortHdlr: true)), invalid);
  });

  test('too many top-level boxes refuse', () {
    expect(
      () => checkInit(
        buildInit(afterMoov: [for (var i = 0; i < 20; i++) box('free')]),
      ),
      invalid,
    );
  });

  test('every allowed object type passes', () {
    for (final aot in [1, 2, 4, 5, 29]) {
      expect(checkInit(buildInit(aot: aot)).sampleRate, 44100, reason: '$aot');
    }
  });

  test('facts take the maximum: 5.1 behind a stereo mp4a, SBR over a core', () {
    expect(checkInit(buildInit(channels: 2, channelConfig: 6)).channels, 6);
    expect(checkInit(buildInit(channels: 2, channelConfig: 7)).channels, 8);
    final he = checkInit(
      buildInit(aot: 5, rateIndex: 7, sbrRateIndex: 4, sampleRate: 22050),
    );
    expect(he.sampleRate, 44100);
    final mdhd = checkInit(buildInit(mdhdTimescale: 48000));
    expect(mdhd.sampleRate, 48000);
    expect(checkInit(buildInit(mp4aRate: 48000)).sampleRate, 48000);
  });
}
