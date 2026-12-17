import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/seek_skin_loader.dart';
import 'package:hilody/src/plugins/domain/package/image_header.dart';
import 'package:hilody/src/plugins/domain/package/lottie_rules.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody_ui/hilody_ui.dart' show lottieDecodeTimeBox;

import '../../plugins/fixtures/image_bytes.dart';
import '../../support/async_settle.dart';
import '../support/fake_skin_codec.dart';

Future<SkinImageResult> _decode(
  FakeCodecFactory f,
  Uint8List bytes, {
  String name = 't.png',
  int frames = 1,
  Duration? timeBox,
}) => f
    .loader(timeBox: timeBox)
    .decode(name, bytes, boxWidth: 16, boxHeight: 16, dpr: 2, frames: frames);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('decodes one image at the box size and disposes its codec', () async {
    final f = FakeCodecFactory();
    final r = await _decode(f, pngBytes(256, 256));
    expect(r, isA<SkinImageDecoded>());
    expect(f.calls, 1);
    expect(f.sizes.single, (32, 32), reason: '16 dp at dpr 2');
    expect(f.codecs.single.disposed, isTrue);
    (r as SkinImageDecoded).image.dispose();
  });

  group('header caps are checked again before any decode', () {
    final cases = <String, (Uint8List, String, String)>{
      'animated png': (
        pngBytes(32, 32, animated: true),
        't.png',
        ImageProblem.animated,
      ),
      'animated webp': (
        webpExtended(32, 32, animated: true),
        't.webp',
        ImageProblem.animated,
      ),
      'too wide': (pngBytes(2049, 16), 't.png', ImageProblem.size),
      'wrong extension': (pngBytes(16, 16), 't.webp', ImageProblem.extension),
      'not an image': (
        Uint8List.fromList([1, 2, 3]),
        't.png',
        ImageProblem.format,
      ),
    };
    cases.forEach((name, c) {
      test(name, () async {
        final f = FakeCodecFactory();
        final r = await _decode(f, c.$1, name: c.$2);
        expect(r, isA<SkinImageRefused>());
        expect((r as SkinImageRefused).reason, c.$3);
        expect(f.calls, 0, reason: 'nothing is decoded');
      });
    });

    test('a strip not divisible by its frames', () async {
      final f = FakeCodecFactory();
      final r = await _decode(f, pngBytes(100, 16), frames: 3);
      expect((r as SkinImageRefused).reason, ImageProblem.size);
      expect(f.calls, 0);
    });
  });

  test('a multi-frame image is refused and nothing leaks', () async {
    final f = FakeCodecFactory()..frames = 4;
    final r = await _decode(f, pngBytes(16, 16));
    expect((r as SkinImageRefused).reason, 'frames');
    expect(f.codecs.single.disposed, isTrue);
  });

  test('a throwing codec is a value, not a throw', () async {
    final f = FakeCodecFactory()..failWith = StateError('boom');
    final r = await _decode(f, pngBytes(16, 16));
    expect((r as SkinImageRefused).reason, 'decode');
  });

  test('the time box returns at once; a late image is disposed', () async {
    final f = FakeCodecFactory()..hold = true;
    final r = await _decode(
      f,
      pngBytes(16, 16),
      timeBox: const Duration(milliseconds: 20),
    );
    expect((r as SkinImageRefused).reason, 'timeout');
    f.release();
    await until(
      () => f.created.isNotEmpty,
      timeout: const Duration(seconds: 2),
      what: 'the late decode to finish',
    );
    await pumpEventQueue();
    expect(f.created, hasLength(1));
    expect(f.live, 0, reason: 'the late image is disposed, not leaked');
  });

  group('decodeSizeFor', () {
    test('never larger than the image', () {
      expect(
        decodeSizeFor(8, 8, frames: 1, boxWidth: 64, boxHeight: 64, dpr: 3),
        (8, 8),
      );
    });

    test('at most 3 x the box, however dense the screen', () {
      expect(
        decodeSizeFor(
          2048,
          2048,
          frames: 1,
          boxWidth: 16,
          boxHeight: 16,
          dpr: 10,
        ),
        (48, 48),
      );
      expect(
        decodeSizeFor(
          2048,
          2048,
          frames: 1,
          boxWidth: 16,
          boxHeight: 16,
          dpr: 0.5,
        ),
        (16, 16),
        reason: 'dpr is at least 1',
      );
    });

    test('a strip keeps its frames equal and fits one frame to the box', () {
      // 8 frames of 128 x 128: each frame is scaled to 24 px (16 dp at 1.5
      // rounded by the dpr clamp 1.5), the strip stays divisible by 8.
      final (w, h) = decodeSizeFor(
        1024,
        128,
        frames: 8,
        boxWidth: 16,
        boxHeight: 16,
        dpr: 2,
      );
      expect(w % 8, 0);
      expect((w / 8, h), (32.0, 32));
    });

    test('a thin box limits by its smaller side', () {
      final (w, h) = decodeSizeFor(
        100,
        100,
        frames: 1,
        boxWidth: 64,
        boxHeight: 8,
        dpr: 1,
      );
      expect((w, h), (8, 8));
    });
  });

  group('decodeLottie runs the rules before the parser', () {
    const thumb = LottieThumb(
      lottie: 'assets/a.json',
      width: 30,
      height: 30,
      anchorX: 0.5,
      anchorY: 0.5,
      recolor: {'label': SkinRoleColor(SkinRole.primary)},
    );
    Uint8List fixture(String name) =>
        File('test/plugins/fixtures/lottie/$name.json').readAsBytesSync();
    final loader = FakeCodecFactory().loader();

    test('a valid file is parsed', () async {
      final r = await loader.decodeLottie(thumb, fixture('valid_vinyl'));
      expect(r, isA<SkinLottieDecoded>());
      expect((r as SkinLottieDecoded).thumb.frameCount, 60);
    });

    final refused = <String, String>{
      'matte': LottieProblem.matte,
      'expression': LottieProblem.expression,
      'image_layer': LottieProblem.layerType,
      'precomp': LottieProblem.assets,
      'deep_nesting': LottieProblem.depth,
      'nodes_20001': LottieProblem.nodes,
      'frames_301': LottieProblem.duration,
      'repeater_1e5': LottieProblem.shape,
      'star_pt_1e5': LottieProblem.starPoints,
      'star_pt_e': LottieProblem.starPoints,
      'slots': LottieProblem.slots,
      'dash_huge': LottieProblem.dash,
      'gradient_p_17': LottieProblem.gradient,
      'gradient_p_1e9': LottieProblem.number,
      'number_huge': LottieProblem.number,
      'unknown_shape_key': LottieProblem.key,
      'dup_ty_rp': LottieProblem.key,
      'parent_cycle': LottieProblem.parentCycle,
      'duplicate_ind': LottieProblem.layerIndex,
      'parent_missing': LottieProblem.parent,
      'merge_mm': LottieProblem.shape,
    };
    refused.forEach((name, reason) {
      test('$name is refused as $reason, never parsed', () async {
        final r = await loader.decodeLottie(thumb, fixture(name));
        expect((r as SkinLottieRefused).reason, reason);
      });
    });

    test('bytes that pass the rules but fail the parser give decode', () async {
      final refusing = SeekSkinLoader(
        codecFactory: FakeCodecFactory().call,
        lottieDecoder: (_, {Duration timeout = lottieDecodeTimeBox}) async =>
            null,
      );
      final r = await refusing.decodeLottie(thumb, fixture('valid_vinyl'));
      expect(r, isA<SkinLottieRefused>());
      expect((r as SkinLottieRefused).reason, 'decode');
    });

    test(
      'bytes that pass the rules and time out in the parser give timeout',
      () async {
        final slow = SeekSkinLoader(
          codecFactory: FakeCodecFactory().call,
          lottieDecoder: (_, {Duration timeout = lottieDecodeTimeBox}) async =>
              throw TimeoutException('slow'),
        );
        final r = await slow.decodeLottie(thumb, fixture('valid_vinyl'));
        expect(r, isA<SkinLottieRefused>());
        expect((r as SkinLottieRefused).reason, 'timeout');
      },
    );

    test('a duplicate layers key parses only the checked layers', () async {
      final r = await loader.decodeLottie(thumb, fixture('dup_layers'));
      // The original holds a hidden layer first; the parser must not see it.
      expect((r as SkinLottieDecoded).thumb.layerCount, 1);
    });

    test('the largest file the rules allow: check and parse times', () async {
      final root = jsonDecode(
        utf8.decode(fixture('valid_vinyl')),
      ) as Map<String, dynamic>;
      final keyframes = [
        for (var i = 0; i < 4000; i++)
          {
            't': i % 60,
            's': [i % 360],
          },
      ];
      final layer = (root['layers'] as List).first as Map<String, dynamic>;
      (layer['ks'] as Map)['r'] = {'a': 1, 'k': keyframes};
      final big = Uint8List.fromList(utf8.encode(jsonEncode(root)));
      final watch = Stopwatch()..start();
      final r = await loader.decodeLottie(thumb, big);
      final ms = watch.elapsedMilliseconds;
      // No timing assertion: the number is for the self-check report.
      debugPrint('lottie ${big.length} bytes: check + parse $ms ms');
      expect(r, isA<SkinLottieDecoded>());
    });
  });
}
