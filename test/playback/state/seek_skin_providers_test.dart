import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/data/seek_skin_loader.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/package/lottie_rules.dart';
import 'package:hilody/src/plugins/domain/package/package_reader.dart';
import 'package:hilody/src/plugins/domain/package/plugin_package.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/state/seek_skin_queue.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KLottieThumb, lottieDecodeTimeBox;

import '../../plugins/state/state_test_support.dart';
import '../../support/async_settle.dart';
import '../support/fake_skin_codec.dart';

const _zips = 'test/plugins/fixtures/seekbar/zips';
const _url = 'https://repo.example.com/plugins.json';

class _Installed {
  _Installed(this.id, this.packageDir, this.package);

  final String id;
  final String packageDir;
  final PluginPackage package;

  InstalledSeekStyle style({UnreadableReason? unreadable}) =>
      InstalledSeekStyle(
        installId: id,
        packageDir: packageDir,
        name: id,
        revision: 1,
        spec: package.manifest.seekbar,
        unreadable: unreadable,
      );

  SeekSkinKey key([double dpr = 2]) => (style: style(), dpr: dpr);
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
  late StateHarness h;
  late FakeCodecFactory codec;

  setUp(() {
    codec = FakeCodecFactory();
    h = StateHarness(
      more: [seekSkinLoaderProvider.overrideWithValue(codec.loader())],
    );
  });
  tearDown(() => h.dispose());

  /// Installs the sample [slug] with its assets written to disk.
  Future<_Installed> install(String slug, {bool writeFiles = true}) async {
    final package = switch (readPackage(
      File('$_zips/$slug.zip').readAsBytesSync(),
    )) {
      Ok(:final value) => value,
      Err(:final error) => fail('refused: $error'),
    };
    final id = repoInstallId(_url, slug);
    final dir = writeFiles
        ? await h.container.read(pluginFilesProvider).write(id, package)
        : 'v1-1';
    await h.container
        .read(pluginRowsProvider)
        .installOrRevive(
          id,
          PluginDraft.fromPackage(package, packageDir: dir),
          PluginSource.repo(_url, slug),
        );
    return _Installed(id, dir, package);
  }

  /// Waits for the plugin list and startup activity scan to settle.
  Future<void> ready() async {
    await h.started();
    await h.settled(installedSeekStylesProvider);
  }

  /// The skin of [p], held by a listener until the test ends (an auto
  /// dispose provider nobody listens to is disposed at its first await).
  Future<DecodedSkin> skinOf(_Installed p) {
    final provider = seekSkinProvider(p.key());
    h.addListener(h.container.listen(provider, (_, _) {}));
    return h.container.read(provider.future);
  }

  test('decodes the sprite and the emitter once, disposes them with the '
      'provider', () async {
    final p = await install('rocket');
    await ready();
    final sub = h.container.listen(seekSkinProvider(p.key()), (_, _) {});
    final skin = await h.container.read(seekSkinProvider(p.key()).future);
    expect(skin.thumb, isNotNull);
    expect(skin.emitter, isNotNull);
    expect(codec.calls, 2);
    expect(codec.live, 2);
    sub.close();
    await Future<void>.delayed(Duration.zero);
    expect(codec.live, 0, reason: 'each image disposed exactly once');
    expect(skin.isDisposed, isTrue);
    skin.dispose(); // a second dispose is a no-op
  });

  test('a rebuild of the plugin list does not touch a held skin', () async {
    final p = await install('rocket');
    await ready();
    final sub = h.container.listen(seekSkinProvider(p.key()), (_, _) {});
    final skin = await h.container.read(seekSkinProvider(p.key()).future);
    await install('neon');
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(skin.isDisposed, isFalse);
    expect(codec.live, 2);
    expect(h.container.read(seekSkinProvider(p.key())).value, same(skin));
    expect(codec.calls, 2, reason: 'never decoded again');
    sub.close();
  });

  test('dispose mid-decode: late images are disposed, none leak', () async {
    final p = await install('rocket');
    await ready();
    codec.hold = true;
    final sub = h.container.listen(seekSkinProvider(p.key()), (_, _) {});
    await until(
      () => codec.heldCount > 0,
      timeout: const Duration(seconds: 2),
      what: 'the decode to be held',
    );
    expect(codec.heldCount, 1);
    sub.close();
    await Future<void>.delayed(Duration.zero);
    codec.release();
    for (var i = 0; i < 20; i++) {
      // reuse-ok: test-real-sleep: negative-wait: the released decode must leave no live image; live and calls are checked after the loop
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(codec.live, 0);
    expect(codec.calls, 1, reason: 'the emitter was never decoded');
  });

  test(
    'at most two skins decode at once; a dropped job never starts',
    () async {
      final a = await install('rocket');
      final b = await install('snail');
      final c = await install('car');
      final d = await install('cat');
      await ready();
      codec.hold = true;
      final subs = [
        for (final p in [a, b, c])
          h.container.listen(seekSkinProvider(p.key()), (_, _) {}),
      ];
      await until(
        () => codec.heldCount >= 2,
        timeout: const Duration(seconds: 2),
        what: 'two decodes to be held',
      );
      expect(codec.heldCount, 2);
      expect(codec.maxInFlight, 2);
      // A fourth waits too, then is dropped before a slot is free.
      final waiting = h.container.listen(seekSkinProvider(d.key()), (_, _) {});
      // reuse-ok: test-real-sleep: negative-wait: a fourth skin must not start decoding while both slots are held; the cap check follows
      await Future<void>.delayed(const Duration(milliseconds: 20));
      waiting.close();
      final dropped = subs.last;
      dropped.close();
      // autoDispose runs on a later turn: let both dropped skins dispose.
      // reuse-ok: test-real-sleep: setup: autoDispose of the dropped skins runs on a later turn; no signal to poll
      await Future<void>.delayed(const Duration(milliseconds: 20));
      codec.release();
      for (var i = 0; i < 40; i++) {
        // reuse-ok: test-real-sleep: negative-wait: the cap must hold while the remaining skins finish; maxInFlight is checked after the loop
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(codec.maxInFlight, 2, reason: 'never more than two decodes');
      // rocket decodes thumb + emitter, snail only its thumb: a dropped job
      // never reaches the codec at all (car and cat are never decoded).
      expect(codec.calls, 3, reason: 'only a and b were decoded');
      // Skins a and b are held; c and d were dropped without a decode or were
      // disposed: only a and b keep images.
      final heldImages = [
        for (final p in [a, b]) ...[
          if (h.container.read(seekSkinProvider(p.key())).value!.thumb != null)
            1,
          if (h.container.read(seekSkinProvider(p.key())).value!.emitter !=
              null)
            1,
        ],
      ].length;
      expect(codec.live, heldImages);
      for (final s in subs) {
        s.close();
      }
    },
  );

  test('an unreadable plugin has an empty skin, nothing decoded', () async {
    final p = await install('rocket');
    for (final reason in UnreadableReason.values) {
      final provider = seekSkinProvider((
        style: p.style(unreadable: reason),
        dpr: 2,
      ));
      h.addListener(h.container.listen(provider, (_, _) {}));
      final skin = await h.container.read(provider.future);
      expect(skin.thumb, isNull);
      expect(skin.emitter, isNull);
    }
    expect(codec.calls, 0);
  });

  test('an asset that cannot be read leaves the skin without it', () async {
    final p = await install('rocket', writeFiles: false);
    await ready();
    final skin = await skinOf(p);
    expect(skin.thumb, isNull);
    expect(skin.emitter, isNull);
    expect(codec.calls, 0);
  });

  test('a refused decode is recorded by asset name, never thrown', () async {
    final p = await install('rocket');
    await ready();
    codec.frames = 3;
    final skin = await skinOf(p);
    expect(skin.thumb, isNull);
    expect(skin.problems.values.toSet(), {'frames'});
    expect(codec.live, 0);
  });

  group('decodeSkin', () {
    test('cancelling disposes what was decoded', () async {
      final p = await install('rocket');
      var cancelAfterFirst = false;
      final result = await decodeSkin(
        p.package.manifest.seekbar!,
        p.package.assets,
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
      final p = await install('neon');
      final skin = (await decodeSkin(
        p.package.manifest.seekbar!,
        p.package.assets,
        2,
        loader: codec.loader(),
      ))!;
      expect(skin.thumb, isNull);
      expect(skin.emitter, isNull);
      expect(codec.calls, 0);
    });

    test('a missing asset is a problem by name', () async {
      final p = await install('rocket');
      final skin = (await decodeSkin(
        p.package.manifest.seekbar!,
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
    final p = await install('rocket');
    final held = HeldSkinPackage(
      spec: p.package.manifest.seekbar!,
      assets: p.package.assets,
      dpr: 2,
    );
    final sub = h.container.listen(packageSkinProvider(held), (_, _) {});
    final skin = await h.container.read(packageSkinProvider(held).future);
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

    test('near densities make one key, so one decode', () async {
      final p = await install('rocket');
      expect(seekSkinKey(p.style(), 2.6), seekSkinKey(p.style(), 2.55));
      expect(seekSkinKey(p.style(), 2.6), isNot(seekSkinKey(p.style(), 3)));
    });
  });

  group('timeout retry', () {
    Future<StateHarness> harnessWith(SeekSkinLoader loader) async {
      return StateHarness(
        more: [seekSkinLoaderProvider.overrideWithValue(loader)],
      );
    }

    Future<_Installed> installIn(StateHarness harness, String slug) async {
      final package = switch (readPackage(
        File('$_zips/$slug.zip').readAsBytesSync(),
      )) {
        Ok(:final value) => value,
        Err(:final error) => fail('refused: $error'),
      };
      final id = repoInstallId(_url, slug);
      final dir = await harness.container
          .read(pluginFilesProvider)
          .write(id, package);
      await harness.container
          .read(pluginRowsProvider)
          .installOrRevive(
            id,
            PluginDraft.fromPackage(package, packageDir: dir),
            PluginSource.repo(_url, slug),
          );
      return _Installed(id, dir, package);
    }

    HeldSkinPackage heldOf(_Installed p) => HeldSkinPackage(
      spec: p.package.manifest.seekbar!,
      assets: p.package.assets,
      dpr: 2,
    );

    test(
      'seekSkinProvider retries once after timeout and keeps thumb',
      () async {
        final c = FakeCodecFactory();
        final loader = _ScriptedSkinLoader(
          codecFactory: c.call,
          shouldTimeout: (call, _) => call == 1,
        );
        final harness = await harnessWith(loader);
        addTearDown(harness.dispose);
        final p = await installIn(harness, 'snail');
        final provider = seekSkinProvider(p.key());
        final sub = harness.container.listen(provider, (_, _) {});
        final skin = await harness.container.read(provider.future);
        expect(skin.thumb, isNotNull);
        expect(skin.problems, isEmpty);
        expect(loader.decodeCalls, 2);
        expect(c.live, 1);
        sub.close();
        await Future<void>.delayed(Duration.zero);
        expect(c.live, 0);
      },
    );

    test('seekSkinProvider stops after two timeouts without looping', () async {
      final c = FakeCodecFactory();
      final loader = _ScriptedSkinLoader(
        codecFactory: c.call,
        shouldTimeout: (_, _) => true,
      );
      final harness = await harnessWith(loader);
      addTearDown(harness.dispose);
      final p = await installIn(harness, 'snail');
      final provider = seekSkinProvider(p.key());
      final sub = harness.container.listen(provider, (_, _) {});
      final skin = await harness.container.read(provider.future);
      expect(skin.thumb, isNull);
      expect(skin.problems.values, contains('timeout'));
      expect(loader.decodeCalls, 2);
      expect(c.live, 0);
      sub.close();
    });

    test(
      'seekSkinProvider disposes attempt 1 thumb when emitter times out',
      () async {
        final c = FakeCodecFactory();
        // rocket decodes thumb (call 1) then emitter (call 2); timeout call 2.
        final loader = _ScriptedSkinLoader(
          codecFactory: c.call,
          shouldTimeout: (call, _) => call == 2,
        );
        final harness = await harnessWith(loader);
        addTearDown(harness.dispose);
        final p = await installIn(harness, 'rocket');
        final provider = seekSkinProvider(p.key());
        final sub = harness.container.listen(provider, (_, _) {});
        final skin = await harness.container.read(provider.future);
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

    test('seekSkinProvider disposed between attempts skips retry and disposes attempt 1', () async {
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
      final harness = await harnessWith(loader);
      addTearDown(harness.dispose);
      final queue = harness.container.read(seekSkinQueueProvider);
      final p = await installIn(harness, 'rocket');
      final blockerA = await installIn(harness, 'snail');
      final blockerB = await installIn(harness, 'car');

      final sub = harness.container.listen(
        seekSkinProvider(p.key()),
        (_, _) {},
      );
      await emitterReached.future;
      expect(c.live, 1, reason: 'attempt 1 thumb decoded');

      // Fill the remaining slot and queue a second blocker so p's retry must
      // wait in the queue behind blockerA and blockerB.
      c.hold = true;
      final subA = harness.container.listen(
        seekSkinProvider(blockerA.key()),
        (_, _) {},
      );
      final subB = harness.container.listen(
        seekSkinProvider(blockerB.key()),
        (_, _) {},
      );
      await until(
        () => c.heldCount >= 1,
        timeout: const Duration(seconds: 2),
        what: 'blockerA to occupy the second slot',
      );

      // Let attempt 1 finish with emitter timeout; blockerB takes the freed
      // slot while p disposes attempt 1 and enqueues attempt 2.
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
      // Calls so far: rocket thumb (1), rocket emitter (2), blockerA (3), blockerB (4).
      final callsBeforeDispose = loader.decodeCalls;

      sub.close();
      await Future<void>.delayed(Duration.zero);
      c.release();
      await harness.container.read(seekSkinProvider(blockerA.key()).future);
      await harness.container.read(seekSkinProvider(blockerB.key()).future);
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

    test('seekSkinProvider retries a timed-out Lottie decode once', () async {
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
      final harness = await harnessWith(loader);
      addTearDown(harness.dispose);
      final p = await installIn(harness, 'vinyl');
      final provider = seekSkinProvider(p.key());
      final sub = harness.container.listen(provider, (_, _) {});
      final skin = await harness.container.read(provider.future);
      expect(skin.lottie, isNotNull);
      expect(skin.problems, isEmpty);
      expect(lottieCalls, 2);
      sub.close();
    });

    test(
      'packageSkinProvider retries once after timeout and keeps thumb',
      () async {
        final c = FakeCodecFactory();
        final loader = _ScriptedSkinLoader(
          codecFactory: c.call,
          shouldTimeout: (call, _) => call == 1,
        );
        final harness = await harnessWith(loader);
        addTearDown(harness.dispose);
        final p = await installIn(harness, 'snail');
        final held = heldOf(p);
        final provider = packageSkinProvider(held);
        final sub = harness.container.listen(provider, (_, _) {});
        final skin = await harness.container.read(provider.future);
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
        final harness = await harnessWith(loader);
        addTearDown(harness.dispose);
        final p = await installIn(harness, 'snail');
        final held = heldOf(p);
        final provider = packageSkinProvider(held);
        final sub = harness.container.listen(provider, (_, _) {});
        final skin = await harness.container.read(provider.future);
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
        final harness = await harnessWith(loader);
        addTearDown(harness.dispose);
        final p = await installIn(harness, 'rocket');
        final held = heldOf(p);
        final provider = packageSkinProvider(held);
        final sub = harness.container.listen(provider, (_, _) {});
        final skin = await harness.container.read(provider.future);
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
      final harness = await harnessWith(loader);
      addTearDown(harness.dispose);
      final queue = harness.container.read(seekSkinQueueProvider);
      final p = await installIn(harness, 'rocket');
      final blockerA = await installIn(harness, 'snail');
      final blockerB = await installIn(harness, 'car');
      final heldP = heldOf(p);
      final heldA = heldOf(blockerA);
      final heldB = heldOf(blockerB);

      final sub = harness.container.listen(
        packageSkinProvider(heldP),
        (_, _) {},
      );
      await emitterReached.future;
      expect(c.live, 1);

      c.hold = true;
      final subA = harness.container.listen(
        packageSkinProvider(heldA),
        (_, _) {},
      );
      final subB = harness.container.listen(
        packageSkinProvider(heldB),
        (_, _) {},
      );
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
      await harness.container.read(packageSkinProvider(heldA).future);
      await harness.container.read(packageSkinProvider(heldB).future);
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
        final harness = await harnessWith(loader);
        addTearDown(harness.dispose);
        final p = await installIn(harness, 'vinyl');
        final held = heldOf(p);
        final provider = packageSkinProvider(held);
        final sub = harness.container.listen(provider, (_, _) {});
        final skin = await harness.container.read(provider.future);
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
      final harness = await harnessWith(loader);
      addTearDown(harness.dispose);
      final p = await installIn(harness, 'snail');
      final pngBytes = p.package.assets.values.first;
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
        assets: {'shared.png': pngBytes},
        dpr: 2,
      );
      final provider = packageSkinProvider(held);
      final sub = harness.container.listen(provider, (_, _) {});
      final skin = await harness.container.read(provider.future);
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
