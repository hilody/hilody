import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/data/seek_skin_loader.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/state/seek_skin_queue.dart';
import 'package:hilody/src/plugins/domain/package/image_header.dart';
import 'package:hilody/src/plugins/domain/package/lottie_rules.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package_reader.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KLottieThumb, lottieDecodeTimeBox;

import '../../plugins/fixtures/image_bytes.dart';
import '../../support/async_settle.dart';
import '../support/fake_skin_codec.dart';
import '../support/seek_style_fixtures.dart';

const _zips = 'test/plugins/fixtures/skins/zips';

SkinPackage _readSkin(String slug) =>
    switch (readSkinPackage(File('$_zips/$slug.zip').readAsBytesSync())) {
      Ok(:final value) => value,
      Err(:final error) => fail('refused $slug: $error'),
    };

HeldSkinPackage _heldOf(String slug, {double dpr = 2}) {
  final pkg = _readSkin(slug);
  return HeldSkinPackage(
    spec: pkg.manifest.seekbar!,
    assets: pkg.assets,
    dpr: dpr,
  );
}

class _ScriptedSkinLoader extends SeekSkinLoader {
  _ScriptedSkinLoader({
    required super.codecFactory,
    this.shouldTimeout,
    this.refusalFor,
    this.beforeDecode,
  });

  final bool Function(int call, String name)? shouldTimeout;
  final String? Function(int call, String name)? refusalFor;
  final Future<void> Function(int call, String name)? beforeDecode;
  int decodeCalls = 0;

  @override
  Future<SkinImageResult> decode(
    String name,
    Uint8List bytes, {
    required double boxWidth,
    required double boxHeight,
    required double dpr,
    int frames = 1,
  }) async {
    final call = ++decodeCalls;
    await beforeDecode?.call(call, name);
    final refusal = refusalFor?.call(call, name);
    if (refusal != null) {
      return SkinImageRefused(refusal);
    }
    if (shouldTimeout?.call(call, name) ?? false) {
      return const SkinImageRefused('timeout');
    }
    return super.decode(
      name,
      bytes,
      boxWidth: boxWidth,
      boxHeight: boxHeight,
      dpr: dpr,
      frames: frames,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  late FakeCodecFactory codec;

  setUp(() {
    codec = FakeCodecFactory();
    container = ProviderContainer(
      overrides: [seekSkinLoaderProvider.overrideWithValue(codec.loader())],
    );
  });
  tearDown(() => container.dispose());

  group('a scene', () {
    final png = _readSkin('rocket').assets.entries
        .firstWhere((e) => e.key.endsWith('.png'))
        .value;
    const scene = SceneTrack(
      rest: 'assets/rest.png',
      played: 'assets/played.png',
      tileWidth: 40,
    );
    final assets = {'rest.png': png, 'played.png': png};

    test('decodes both tiles for a tileWidth x 72 box', () async {
      final skin = (await decodeSkin(
        const SeekbarSpec(track: scene),
        assets,
        2,
        loader: codec.loader(),
      ))!;
      expect(skin.sceneRest, isNotNull);
      expect(skin.scenePlayed, isNotNull);
      final header = readImageHeader('rest.png', png);
      final size = decodeSizeFor(
        header.width,
        header.height,
        frames: 1,
        boxWidth: 40,
        boxHeight: 72,
        dpr: 2,
      );
      expect(codec.sizes, [size, size]);
      skin.dispose();
      expect(codec.live, 0);
    });

    test('a tall tile is capped by the 72 dp height', () async {
      await decodeSkin(
        const SeekbarSpec(track: scene),
        {'rest.png': pngBytes(240, 1000), 'played.png': pngBytes(240, 1000)},
        2,
        loader: codec.loader(),
      ).then((skin) => skin!.dispose());
      expect(codec.sizes, [(35, 144), (35, 144)]);
    });

    test('a throw at the second picture leaves no image alive', () async {
      final loader = _ScriptedSkinLoader(
        codecFactory: codec.call,
        beforeDecode: (call, _) async {
          if (call == 2) throw StateError('boom');
        },
      );
      await expectLater(
        decodeSkin(const SeekbarSpec(track: scene), assets, 2, loader: loader),
        throwsStateError,
      );
      expect(codec.created, hasLength(1));
      expect(codec.live, 0);
    });

    // Cancelled after the 1st, 2nd and 3rd asset: rest, played, Lottie.
    for (final after in [1, 2, 3]) {
      test('cancelled after asset $after leaves no image alive', () async {
        var checks = 0;
        final result = await decodeSkin(
          const SeekbarSpec(
            track: scene,
            thumb: LottieThumb(
              lottie: 'assets/a.json',
              width: 16,
              height: 16,
              anchorX: 0.5,
              anchorY: 0.5,
            ),
          ),
          {
            ...assets,
            'a.json': File('test/plugins/fixtures/lottie/valid_vinyl.json')
                .readAsBytesSync(),
          },
          2,
          loader: codec.loader(),
          isCancelled: () => ++checks >= after,
        );
        expect(result, isNull);
        expect(codec.created, hasLength(after == 1 ? 1 : 2));
        expect(codec.live, 0);
      });
    }

    test('a first timeout is retried once', () async {
      final loader = _ScriptedSkinLoader(
        codecFactory: codec.call,
        shouldTimeout: (call, _) => call == 1,
      );
      final container = ProviderContainer(
        overrides: [seekSkinLoaderProvider.overrideWithValue(loader)],
      );
      addTearDown(container.dispose);
      final held = HeldSkinPackage(
        spec: const SeekbarSpec(track: scene),
        assets: assets,
        dpr: 2,
      );
      container.listen(packageSkinProvider(held), (_, _) {});
      final skin = await container.read(packageSkinProvider(held).future);
      expect(skin.problems, isEmpty);
      expect(skin.sceneRest, isNotNull);
      expect(skin.scenePlayed, isNotNull);
      expect(loader.decodeCalls, 4);
      expect(codec.live, 2);
    });
  });

  group('decodeSkin', () {
    test('cancelling disposes what was decoded', () async {
      final pkg = _readSkin('rocket');
      var cancelAfterFirst = false;
      final result = await decodeSkin(
        pkg.manifest.seekbar!,
        pkg.assets,
        2,
        loader: codec.loader(),
        isCancelled: () {
          final was = cancelAfterFirst;
          cancelAfterFirst = true;
          return was;
        },
      );
      expect(result, isNull);
      expect(codec.live, 0);
    });

    test('a skin without images decodes to an empty skin', () async {
      final pkg = _readSkin('neon');
      final skin = (await decodeSkin(
        pkg.manifest.seekbar!,
        pkg.assets,
        2,
        loader: codec.loader(),
      ))!;
      expect(skin.thumb, isNull);
      expect(skin.emitter, isNull);
      expect(codec.calls, 0);
    });

    test('a missing asset is a problem by name', () async {
      final pkg = _readSkin('rocket');
      final skin = (await decodeSkin(
        pkg.manifest.seekbar!,
        const {},
        2,
        loader: codec.loader(),
      ))!;
      expect(skin.problems.values, everyElement('missing'));
      expect(skin.problems, hasLength(2));
    });

    group('a Lottie thumb', () {
      const spec = SeekbarSpec(
        track: FlatTrack(),
        thumb: LottieThumb(
          lottie: 'assets/a.json',
          width: 16,
          height: 16,
          anchorX: 0.5,
          anchorY: 0.5,
          recolor: {'label': SkinRoleColor(SkinRole.primary)},
        ),
      );
      Uint8List fixture(String name) =>
          File('test/plugins/fixtures/lottie/$name.json').readAsBytesSync();

      test('is parsed by the loader and kept next to the images', () async {
        final skin = (await decodeSkin(
          spec,
          {'a.json': fixture('valid_vinyl')},
          2,
          loader: codec.loader(),
        ))!;
        expect(skin.lottie, isNotNull);
        expect(skin.thumb, isNull);
        expect(skin.problems, isEmpty);
        expect(codec.calls, 0, reason: 'no image codec for a Lottie file');
      });

      test(
        'a file that breaks a rule is dropped at load, with its reason',
        () async {
          final skin = (await decodeSkin(
            spec,
            {'a.json': fixture('repeater_1e5')},
            2,
            loader: codec.loader(),
          ))!;
          expect(skin.lottie, isNull);
          expect(skin.problems, {'a.json': LottieProblem.shape});
        },
      );

      test('a recolor name the file lacks drops it too', () async {
        const other = SeekbarSpec(
          track: FlatTrack(),
          thumb: LottieThumb(
            lottie: 'assets/a.json',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
            recolor: {'nope': SkinRoleColor(SkinRole.primary)},
          ),
        );
        final skin = (await decodeSkin(
          other,
          {'a.json': fixture('valid_vinyl')},
          2,
          loader: codec.loader(),
        ))!;
        expect(skin.lottie, isNull);
        expect(skin.problems, {'a.json': LottieProblem.recolor});
      });

      test('a missing file is a problem by name', () async {
        final skin = (await decodeSkin(
          spec,
          const {},
          2,
          loader: codec.loader(),
        ))!;
        expect(skin.lottie, isNull);
        expect(skin.problems, {'a.json': 'missing'});
      });
    });
  });

  test('packageSkinProvider decodes a held package and disposes it', () async {
    final held = _heldOf('rocket');
    final sub = container.listen(packageSkinProvider(held), (_, _) {});
    final skin = await container.read(packageSkinProvider(held).future);
    expect(skin.thumb, isNotNull);
    expect(codec.live, 2);
    sub.close();
    await Future<void>.delayed(Duration.zero);
    expect(codec.live, 0);
  });

  group('density key', () {
    test('rounds to a quarter and clamps to 1..4', () {
      expect(normalizeSkinDpr(2.62), 2.5);
      expect(normalizeSkinDpr(2.63), 2.75);
      expect(normalizeSkinDpr(0.4), 1);
      expect(normalizeSkinDpr(9), 4);
      expect(normalizeSkinDpr(double.nan), 1);
      expect(normalizeSkinDpr(double.infinity), 1);
    });

    test('near densities make one key, so one decode', () {
      final style = sampleStyle('rocket');
      expect(seekSkinStyleKey(style, 2.6), seekSkinStyleKey(style, 2.55));
      expect(seekSkinStyleKey(style, 2.6), isNot(seekSkinStyleKey(style, 3)));
    });
  });

  group('timeout retry', () {
    ProviderContainer containerWith(SeekSkinLoader loader) {
      final c = ProviderContainer(
        overrides: [seekSkinLoaderProvider.overrideWithValue(loader)],
      );
      addTearDown(c.dispose);
      return c;
    }

    test(
      'packageSkinProvider retries once after timeout and keeps thumb',
      () async {
        final c = FakeCodecFactory();
        final loader = _ScriptedSkinLoader(
          codecFactory: c.call,
          shouldTimeout: (call, _) => call == 1,
        );
        final ct = containerWith(loader);
        final held = _heldOf('snail');
        final provider = packageSkinProvider(held);
        final sub = ct.listen(provider, (_, _) {});
        final skin = await ct.read(provider.future);
        expect(skin.thumb, isNotNull);
        expect(skin.problems, isEmpty);
        expect(loader.decodeCalls, 2);
        expect(c.live, 1);
        sub.close();
        await Future<void>.delayed(Duration.zero);
        expect(c.live, 0);
      },
    );

    test(
      'packageSkinProvider stops after two timeouts without looping',
      () async {
        final c = FakeCodecFactory();
        final loader = _ScriptedSkinLoader(
          codecFactory: c.call,
          shouldTimeout: (_, _) => true,
        );
        final ct = containerWith(loader);
        final held = _heldOf('snail');
        final provider = packageSkinProvider(held);
        final sub = ct.listen(provider, (_, _) {});
        final skin = await ct.read(provider.future);
        expect(skin.thumb, isNull);
        expect(skin.problems.values, contains('timeout'));
        expect(loader.decodeCalls, 2);
        expect(c.live, 0);
        sub.close();
      },
    );

    test(
      'packageSkinProvider disposes attempt 1 thumb when emitter times out',
      () async {
        final c = FakeCodecFactory();
        final loader = _ScriptedSkinLoader(
          codecFactory: c.call,
          shouldTimeout: (call, _) => call == 2,
        );
        final ct = containerWith(loader);
        final held = _heldOf('rocket');
        final provider = packageSkinProvider(held);
        final sub = ct.listen(provider, (_, _) {});
        final skin = await ct.read(provider.future);
        expect(skin.thumb, isNotNull);
        expect(skin.emitter, isNotNull);
        expect(skin.problems, isEmpty);
        expect(loader.decodeCalls, 4);
        expect(c.created, hasLength(3));
        expect(c.live, 2, reason: 'attempt 1 thumb was disposed before retry');
        sub.close();
        await Future<void>.delayed(Duration.zero);
        expect(c.live, 0);
      },
    );

    test('packageSkinProvider disposed between attempts skips retry and disposes attempt 1', () async {
      final c = FakeCodecFactory();
      final emitterReached = Completer<void>();
      final releaseEmitter = Completer<void>();
      final loader = _ScriptedSkinLoader(
        codecFactory: c.call,
        beforeDecode: (call, _) async {
          if (call == 2) {
            emitterReached.complete();
            await releaseEmitter.future;
          }
        },
        shouldTimeout: (call, _) => call == 2,
      );
      final ct = containerWith(loader);
      final queue = ct.read(seekSkinQueueProvider);
      final heldP = _heldOf('rocket');
      final heldA = _heldOf('snail');
      final heldB = _heldOf('car');

      final sub = ct.listen(packageSkinProvider(heldP), (_, _) {});
      await emitterReached.future;
      expect(c.live, 1);

      c.hold = true;
      final subA = ct.listen(packageSkinProvider(heldA), (_, _) {});
      final subB = ct.listen(packageSkinProvider(heldB), (_, _) {});
      await until(
        () => c.heldCount >= 1,
        timeout: const Duration(seconds: 2),
        what: 'blockerA to occupy the second slot',
      );

      releaseEmitter.complete();
      await until(
        () =>
            c.heldCount >= 2 &&
            c.live == 0 &&
            queue.running == 2 &&
            queue.waiting == 1,
        timeout: const Duration(seconds: 2),
        what: 'attempt 1 disposed, blockers active, and retry queued',
      );
      expect(c.live, 0);
      expect(queue.waiting, 1, reason: 'retry is queued while subscribed');
      final callsBeforeDispose = loader.decodeCalls;

      sub.close();
      await Future<void>.delayed(Duration.zero);
      c.release();
      await ct.read(packageSkinProvider(heldA).future);
      await ct.read(packageSkinProvider(heldB).future);
      await until(
        () => queue.running == 0 && queue.waiting == 0,
        timeout: const Duration(seconds: 2),
        what: 'the decode queue to drain',
      );

      expect(
        loader.decodeCalls,
        callsBeforeDispose,
        reason: 'disposed provider never starts its retry',
      );
      subA.close();
      subB.close();
      await Future<void>.delayed(Duration.zero);
      expect(c.live, 0);
    });

    test(
      'packageSkinProvider retries a timed-out Lottie decode once',
      () async {
        final c = FakeCodecFactory();
        var lottieCalls = 0;
        final loader = SeekSkinLoader(
          codecFactory: c.call,
          lottieDecoder: (bytes, {Duration timeout = lottieDecodeTimeBox}) {
            lottieCalls++;
            if (lottieCalls == 1) {
              return Future<KLottieThumb?>.error(TimeoutException('slow'));
            }
            return KLottieThumb.decode(bytes, timeout: timeout);
          },
        );
        final ct = containerWith(loader);
        final held = _heldOf('vinyl');
        final provider = packageSkinProvider(held);
        final sub = ct.listen(provider, (_, _) {});
        final skin = await ct.read(provider.future);
        expect(skin.lottie, isNotNull);
        expect(skin.problems, isEmpty);
        expect(lottieCalls, 2);
        sub.close();
      },
    );

    test('retries when a shared PNG times out on thumb and fails decode on emitter', () async {
      final c = FakeCodecFactory();
      final loader = _ScriptedSkinLoader(
        codecFactory: c.call,
        refusalFor: (call, _) => switch (call) {
          1 => 'timeout',
          2 => 'decode',
          _ => null,
        },
      );
      final ct = containerWith(loader);
      final snailPng = _readSkin('snail').assets.values.first;
      const spec = SeekbarSpec(
        track: FlatTrack(),
        thumb: SpriteThumb(
          image: 'assets/shared.png',
          width: 16,
          height: 16,
          anchorX: 0.5,
          anchorY: 0.5,
        ),
        emitter: SeekbarEmitter(
          image: 'assets/shared.png',
          width: 12,
          height: 12,
          rate: 4,
          lifeMin: 0.5,
          lifeMax: 1.0,
          velocityXMin: -10,
          velocityXMax: 10,
          velocityYMin: -10,
          velocityYMax: -5,
        ),
      );
      final held = HeldSkinPackage(
        spec: spec,
        assets: {'shared.png': snailPng},
        dpr: 2,
      );
      final provider = packageSkinProvider(held);
      final sub = ct.listen(provider, (_, _) {});
      final skin = await ct.read(provider.future);
      expect(loader.decodeCalls, 4);
      expect(skin.thumb, isNotNull);
      expect(skin.emitter, isNotNull);
      expect(skin.problems, isEmpty);
      expect(c.live, 2);
      sub.close();
      await Future<void>.delayed(Duration.zero);
      expect(c.live, 0);
    });
  });
}
