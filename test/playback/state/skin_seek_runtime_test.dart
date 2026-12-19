import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/seek_skin_loader.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';
import 'package:hilody/src/playback/domain/seek_style_draw.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/state/seek_skin_queue.dart';
import 'package:hilody/src/playback/state/seek_style_draw_provider.dart';
import 'package:hilody/src/playback/ui/seek_style_render.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/domain/package/image_header.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:material_ui/material_ui.dart' show ColorScheme;

import '../../plugins/fixtures/image_bytes.dart';
import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
import '../support/fake_skin_codec.dart';
import '../support/seek_style_fixtures.dart';

String _skinId(int n) => 'skin-${n.toRadixString(16).padLeft(32, '0')}';

/// [validPng] sliced right after its complete IHDR chunk (8-byte signature +
/// 25-byte IHDR chunk including its real CRC, no IDAT or IEND). Passes
/// [readImageHeader] and fails real image decoding due to truncation alone.
Uint8List _pngTruncatedAfterIhdr(Uint8List validPng) =>
    Uint8List.fromList(validPng.sublist(0, 33));

/// A real, valid PNG encoded by Flutter's image codec.
Future<Uint8List> _validPngBytes() async {
  final image = await makeTestImage();
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

class _CountingInstalledSkinSeekStyles extends InstalledSkinSeekStylesNotifier {
  _CountingInstalledSkinSeekStyles(this._initial);

  final AsyncValue<InstalledSkinSeekStyles> _initial;
  int builds = 0;

  @override
  AsyncValue<InstalledSkinSeekStyles> build() {
    builds++;
    return _initial;
  }

  void emit(Iterable<InstalledSkinSeekStyle> styles) =>
      state = AsyncData(InstalledSkinSeekStyles(styles));

  void emitLoading() => state = const AsyncLoading();

  void emitError(Object error) => state = AsyncError(error, StackTrace.current);
}

class _ScriptedLoader extends SeekSkinLoader {
  _ScriptedLoader({required super.codecFactory, required this.refusalFor});

  final String? Function(int call, String name) refusalFor;
  int decodeCalls = 0;

  @override
  Future<SkinImageResult> decode(
    String name,
    Uint8List bytes, {
    required double boxWidth,
    required double boxHeight,
    required double dpr,
    int frames = 1,
  }) {
    final call = ++decodeCalls;
    final refusal = refusalFor(call, name);
    if (refusal != null) {
      return Future.value(SkinImageRefused(refusal));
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

const _spriteSpec = SeekbarSpec(
  track: FlatTrack(),
  primary: SkinRgbColor(0x112233),
  thumb: SpriteThumb(
    image: 'assets/t.png',
    width: 16,
    height: 16,
    anchorX: 0.5,
    anchorY: 0.5,
  ),
);

const _squiggleSpriteSpec = SeekbarSpec(
  track: SquigTrack(),
  primary: SkinRgbColor(0x112233),
  thumb: SpriteThumb(
    image: 'assets/t.png',
    width: 16,
    height: 16,
    anchorX: 0.5,
    anchorY: 0.5,
  ),
);

const _spriteAndEmitterSpec = SeekbarSpec(
  track: WaveTrack(kind: WaveKind.bars),
  thumb: SpriteThumb(
    image: 'assets/t.png',
    width: 16,
    height: 16,
    anchorX: 0.5,
    anchorY: 0.5,
  ),
  emitter: SeekbarEmitter(
    image: 'assets/e.png',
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

const _lottieSpec = SeekbarSpec(
  track: SquigTrack(),
  thumb: LottieThumb(
    lottie: 'assets/a.json',
    width: 16,
    height: 16,
    anchorX: 0.5,
    anchorY: 0.5,
    recolor: {'label': SkinRoleColor(SkinRole.primary)},
  ),
);

InstalledSkinSeekStyle _skin(
  int n, {
  SeekbarSpec? spec = _spriteSpec,
  int version = 1,
  String sha256 = 'sha-v1',
  int revision = 1,
  UnreadableReason? unreadable,
  SkinAssetReader? readAsset,
}) => InstalledSkinSeekStyle(
  installId: _skinId(n),
  name: 'Skin $n',
  version: version,
  sha256: sha256,
  revision: revision,
  spec: spec,
  unreadable: unreadable,
  readAsset: readAsset,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer makeContainer({
    MemorySettingsStore? settings,
    _CountingInstalledSkinSeekStyles? skins,
    SeekSkinLoader? loader,
  }) {
    final store = settings ?? MemorySettingsStore();
    return ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(store),
        installedSeekStylesProvider.overrideWith(
          () => FakeInstalledSeekStyles(const []),
        ),
        if (skins != null)
          installedSkinSeekStylesProvider.overrideWith(() => skins),
        if (loader != null) seekSkinLoaderProvider.overrideWithValue(loader),
      ],
    );
  }

  test('installedSkinSeekStylesProvider defaults to an empty settled list', () {
    final container = makeContainer();
    addTearDown(container.dispose);
    final value = container.read(installedSkinSeekStylesProvider);
    expect(value.hasValue, isTrue);
    expect(value.requireValue, InstalledSkinSeekStyles.empty);
  });

  group('skin resolution through providers', () {
    test('loading is pending, then healthy skin resolves without rewriting settings', () async {
      final settings = MemorySettingsStore();
      final id = _skinId(1);
      await settings.write('playback.seek_bar_style', 'skin:$id');
      await settings.write('playback.seek_bar_fallback', 'skin:$id');

      final skins = _CountingInstalledSkinSeekStyles(const AsyncLoading());
      final container = makeContainer(settings: settings, skins: skins);
      addTearDown(container.dispose);

      final pending = container.read(resolvedSeekStyleProvider);
      expect(pending.mainPending, isTrue);
      expect(pending.fallbackPending, isTrue);
      expect(container.read(seekMainDrawProvider), isNull);
      expect(container.read(seekFallbackDrawProvider), isNull);

      final s = _skin(1, spec: _squiggleSpriteSpec);
      skins.emit([s]);

      final resolved = container.read(resolvedSeekStyleProvider);
      expect(resolved.shownMain, DrawnSkin(s));
      expect(resolved.shownFallback, DrawnSkin(s));
      expect(container.read(seekMainDrawProvider)?.skin, s);
      expect(container.read(seekFallbackDrawProvider)?.skin, s);
      expect(
        container.read(seekFallbackDrawProvider)?.base,
        SeekBarStyle.squiggle,
      );
      expect(
        container.read(seekBarFallbackShownProvider),
        SeekBarFallback.squiggle,
      );
      expect(settings.read('playback.seek_bar_style'), 'skin:$id');
      expect(settings.read('playback.seek_bar_fallback'), 'skin:$id');
    });

    test(
      'error in installedSkinSeekStylesProvider falls back to bars and flat',
      () async {
        final settings = MemorySettingsStore();
        final id = _skinId(1);
        await settings.write('playback.seek_bar_style', 'skin:$id');
        await settings.write('playback.seek_bar_fallback', 'skin:$id');

        final skins = _CountingInstalledSkinSeekStyles(
          AsyncError(StateError('db'), StackTrace.current),
        );
        final container = makeContainer(settings: settings, skins: skins);
        addTearDown(container.dispose);

        final resolved = container.read(resolvedSeekStyleProvider);
        expect(resolved.shownMain, const DrawnBuiltin(SeekBarStyle.bars));
        expect(resolved.shownFallback, const DrawnBuiltin(SeekBarStyle.flat));
        expect(resolved.unreadableSkinMain, isNull);
        expect(settings.read('playback.seek_bar_style'), 'skin:$id');
      },
    );
  });

  group('skin decode key and queue', () {
    test(
      'seekSkinStyleKey tracks installId, version, sha256 and normalised dpr',
      () {
        final a = _skin(
          1,
          version: 1,
          sha256: 'aaa',
          readAsset: (_) async => null,
        );
        final sameData = _skin(
          1,
          version: 1,
          sha256: 'aaa',
          readAsset: (_) async => null,
        );
        expect(seekSkinStyleKey(a, 2.55), seekSkinStyleKey(sameData, 2.60));
        expect(
          seekSkinStyleKey(a, 2),
          isNot(seekSkinStyleKey(_skin(2, version: 1, sha256: 'aaa'), 2)),
        );
        expect(
          seekSkinStyleKey(a, 2),
          isNot(seekSkinStyleKey(_skin(1, version: 2, sha256: 'aaa'), 2)),
        );
        expect(
          seekSkinStyleKey(a, 2),
          isNot(seekSkinStyleKey(_skin(1, version: 1, sha256: 'bbb'), 2)),
        );
        expect(seekSkinStyleKey(a, 2), isNot(seekSkinStyleKey(a, 3)));
      },
    );

    test(
      'decodes sprite and emitter via readAsset and disposes on unsubscribe',
      () async {
        final codec = FakeCodecFactory();
        final requested = <String>[];
        final s = _skin(
          1,
          spec: _spriteAndEmitterSpec,
          readAsset: (name) async {
            requested.add(name);
            return pngBytes(16, 16);
          },
        );
        final container = makeContainer(loader: codec.loader());
        addTearDown(container.dispose);

        final provider = seekSkinStyleProvider(seekSkinStyleKey(s, 2));
        final sub = container.listen(provider, (_, _) {});
        final decoded = await container.read(provider.future);

        expect(requested, ['t.png', 'e.png']);
        expect(decoded.thumb, isNotNull);
        expect(decoded.emitter, isNotNull);
        expect(decoded.problems, isEmpty);
        expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
        expect(codec.live, 2);

        sub.close();
        await Future<void>.delayed(Duration.zero);
        expect(codec.live, 0);
        expect(decoded.isDisposed, isTrue);
      },
    );

    test('decodes Lottie thumb via readAsset', () async {
      final codec = FakeCodecFactory();
      final vinyl = File('test/plugins/fixtures/lottie/valid_vinyl.json')
          .readAsBytesSync();
      final s = _skin(
        1,
        spec: _lottieSpec,
        readAsset: (name) async => name == 'a.json' ? vinyl : null,
      );
      final container = makeContainer(loader: codec.loader());
      addTearDown(container.dispose);

      final provider = seekSkinStyleProvider(seekSkinStyleKey(s, 2));
      final sub = container.listen(provider, (_, _) {});
      final decoded = await container.read(provider.future);

      expect(decoded.lottie, isNotNull);
      expect(decoded.problems, isEmpty);
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
      sub.close();
    });

    test(
      'track-only skin with null readAsset decodes cleanly without failure',
      () async {
        final codec = FakeCodecFactory();
        final s = _skin(
          1,
          spec: const SeekbarSpec(track: WaveTrack(kind: WaveKind.bars)),
          readAsset: null,
        );
        final container = makeContainer(loader: codec.loader());
        addTearDown(container.dispose);

        final provider = seekSkinStyleProvider(seekSkinStyleKey(s, 2));
        final sub = container.listen(provider, (_, _) {});
        final decoded = await container.read(provider.future);

        expect(decoded.problems, isEmpty);
        expect(codec.calls, 0);
        expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
        sub.close();
      },
    );

    test('respects the shared concurrency cap of 2 and does not mark cancelled jobs failed', () async {
      final codec = FakeCodecFactory()..hold = true;
      final skins = [
        for (var i = 1; i <= 3; i++)
          _skin(i, readAsset: (_) async => pngBytes(16, 16)),
      ];
      final container = makeContainer(loader: codec.loader());
      addTearDown(container.dispose);

      final subs = [
        for (final s in skins)
          container.listen(
            seekSkinStyleProvider(seekSkinStyleKey(s, 2)),
            (_, _) {},
          ),
      ];
      await until(
        () => codec.heldCount >= 2,
        timeout: const Duration(seconds: 2),
        what: 'two skin decodes to be held',
      );
      expect(codec.maxInFlight, 2);
      expect(container.read(seekSkinQueueProvider).waiting, 1);

      // Cancel the queued third job before releasing.
      subs.last.close();
      await Future<void>.delayed(Duration.zero);
      codec.release();

      await container.read(
        seekSkinStyleProvider(seekSkinStyleKey(skins[0], 2)).future,
      );
      await container.read(
        seekSkinStyleProvider(seekSkinStyleKey(skins[1], 2)).future,
      );
      expect(codec.calls, 2);
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);

      for (final sub in subs) {
        sub.close();
      }
      await Future<void>.delayed(Duration.zero);
      expect(codec.live, 0);
    });

    test('retries once on timeout: codec or reader TimeoutException recovers on second attempt', () async {
      final codec1 = FakeCodecFactory();
      final recoverLoader = _ScriptedLoader(
        codecFactory: codec1.call,
        refusalFor: (call, _) => call == 1 ? 'timeout' : null,
      );
      final s1 = _skin(1, readAsset: (_) async => pngBytes(16, 16));
      final c1 = makeContainer(
        skins: _CountingInstalledSkinSeekStyles(
          AsyncData(InstalledSkinSeekStyles([s1])),
        ),
        loader: recoverLoader,
      );
      addTearDown(c1.dispose);

      final p1 = seekSkinStyleProvider(seekSkinStyleKey(s1, 2));
      final sub1 = c1.listen(p1, (_, _) {});
      final d1 = await c1.read(p1.future);
      expect(recoverLoader.decodeCalls, 2);
      expect(d1.thumb, isNotNull);
      expect(d1.problems, isEmpty);
      expect(c1.read(skinDecodeFailuresProvider).isEmpty, isTrue);
      sub1.close();

      // A reader throwing TimeoutException on attempt 1 goes through the
      // timeout retry path, not straight to `missing`.
      final codec2 = FakeCodecFactory();
      var readCalls = 0;
      final s2 = _skin(
        2,
        readAsset: (_) async {
          readCalls++;
          if (readCalls == 1) {
            throw TimeoutException('slow disk');
          }
          return pngBytes(16, 16);
        },
      );
      final c2 = makeContainer(
        skins: _CountingInstalledSkinSeekStyles(
          AsyncData(InstalledSkinSeekStyles([s2])),
        ),
        loader: codec2.loader(),
      );
      addTearDown(c2.dispose);

      final p2 = seekSkinStyleProvider(seekSkinStyleKey(s2, 2));
      final sub2 = c2.listen(p2, (_, _) {});
      final d2 = await c2.read(p2.future);
      expect(readCalls, 2);
      expect(d2.thumb, isNotNull);
      expect(d2.problems, isEmpty);
      expect(c2.read(skinDecodeFailuresProvider).isEmpty, isTrue);
      sub2.close();
    });

    test('final timeout after retry marks skin failed, falls back to bars and flat, and skips re-decode on new subscription', () async {
      final codec = FakeCodecFactory();
      final slowLoader = _ScriptedLoader(
        codecFactory: codec.call,
        refusalFor: (_, _) => 'timeout',
      );
      var readCalls = 0;
      final id = _skinId(2);
      final s = _skin(
        2,
        spec: _squiggleSpriteSpec,
        readAsset: (_) async {
          readCalls++;
          return pngBytes(16, 16);
        },
      );
      final settings = MemorySettingsStore();
      await settings.write('playback.seek_bar_style', 'skin:$id');
      await settings.write('playback.seek_bar_fallback', 'skin:$id');
      final skins = _CountingInstalledSkinSeekStyles(
        AsyncData(InstalledSkinSeekStyles([s])),
      );
      final container = makeContainer(
        settings: settings,
        skins: skins,
        loader: slowLoader,
      );
      addTearDown(container.dispose);

      // Before decode: resolves to the squiggle skin for both main and ★.
      expect(
        container.read(resolvedSeekStyleProvider).shownFallback,
        DrawnSkin(s),
      );
      expect(
        container.read(seekBarFallbackShownProvider),
        SeekBarFallback.squiggle,
      );

      final p1 = seekSkinStyleProvider(seekSkinStyleKey(s, 2));
      final sub1 = container.listen(p1, (_, _) {});
      final d1 = await container.read(p1.future);
      expect(slowLoader.decodeCalls, 2);
      expect(readCalls, 2);
      expect(d1.problems, {'t.png': 'timeout'});
      expect(container.read(skinDecodeFailuresProvider).isFailed(s), isTrue);

      // Resolver falls back: main -> bars, ★ -> flat; stored values kept.
      final resolved = container.read(resolvedSeekStyleProvider);
      expect(resolved.shownMain, const DrawnBuiltin(SeekBarStyle.bars));
      expect(resolved.unreadableSkinMain?.installId, id);
      expect(resolved.unreadableSkinMain?.unreadable, UnreadableReason.broken);
      expect(resolved.shownFallback, const DrawnBuiltin(SeekBarStyle.flat));
      expect(resolved.unreadableSkinFallback?.installId, id);
      expect(
        resolved.unreadableSkinFallback?.unreadable,
        UnreadableReason.broken,
      );
      expect(
        container.read(seekBarFallbackShownProvider),
        SeekBarFallback.flat,
      );
      expect(settings.read('playback.seek_bar_style'), 'skin:$id');
      expect(settings.read('playback.seek_bar_fallback'), 'skin:$id');

      // Dispose and re-subscribe: must not repeat reads or decodes while
      // the stamp is in the failure set (same or different dpr).
      sub1.close();
      await Future<void>.delayed(Duration.zero);

      final p2 = seekSkinStyleProvider(seekSkinStyleKey(s, 2));
      final sub2 = container.listen(p2, (_, _) {});
      final d2 = await container.read(p2.future);
      expect(d2.thumb, isNull);
      expect(d2.problems, isEmpty);
      expect(slowLoader.decodeCalls, 2);
      expect(readCalls, 2);
      sub2.close();

      final p3 = seekSkinStyleProvider(seekSkinStyleKey(s, 3));
      final sub3 = container.listen(p3, (_, _) {});
      final d3 = await container.read(p3.future);
      expect(d3.thumb, isNull);
      expect(d3.problems, isEmpty);
      expect(slowLoader.decodeCalls, 2);
      expect(readCalls, 2);
      sub3.close();
    });

    test('hung asset reads time out, free queue slots for a third skin and plugin preview, and fail after retry', () async {
      final codec = FakeCodecFactory();
      var hung1Reads = 0;
      var hung2Reads = 0;
      final hung1 = _skin(
        1,
        readAsset: (_) {
          hung1Reads++;
          return Completer<Uint8List?>().future;
        },
      );
      final hung2 = _skin(
        2,
        readAsset: (_) {
          hung2Reads++;
          return Completer<Uint8List?>().future;
        },
      );
      var thirdReads = 0;
      final third = _skin(
        3,
        readAsset: (_) async {
          thirdReads++;
          return pngBytes(16, 16);
        },
      );
      final pluginPreview = HeldSkinPackage(
        spec: _spriteSpec,
        assets: {'t.png': pngBytes(16, 16)},
        dpr: 2,
      );

      final container = makeContainer(
        skins: _CountingInstalledSkinSeekStyles(
          AsyncData(InstalledSkinSeekStyles([hung1, hung2, third])),
        ),
        loader: codec.loader(timeBox: const Duration(milliseconds: 30)),
      );
      addTearDown(container.dispose);

      final pHung1 = seekSkinStyleProvider(seekSkinStyleKey(hung1, 2));
      final pHung2 = seekSkinStyleProvider(seekSkinStyleKey(hung2, 2));
      final pThird = seekSkinStyleProvider(seekSkinStyleKey(third, 2));
      final pPlugin = packageSkinProvider(pluginPreview);

      final subHung1 = container.listen(pHung1, (_, _) {});
      final subHung2 = container.listen(pHung2, (_, _) {});
      await until(
        () => hung1Reads == 1 && hung2Reads == 1,
        timeout: const Duration(seconds: 2),
        what: 'both hung readers to enter the queue',
      );
      final subThird = container.listen(pThird, (_, _) {});
      final subPlugin = container.listen(pPlugin, (_, _) {});
      expect(container.read(seekSkinQueueProvider).running, 2);
      expect(container.read(seekSkinQueueProvider).waiting, 2);
      expect(thirdReads, 0);

      // Once the first read bound expires, both waiting jobs run and succeed.
      final dThird = await container
          .read(pThird.future)
          .timeout(const Duration(seconds: 2));
      final dPlugin = await container
          .read(pPlugin.future)
          .timeout(const Duration(seconds: 2));
      expect(thirdReads, 1);
      expect(dThird.thumb, isNotNull);
      expect(dThird.problems, isEmpty);
      expect(dPlugin.thumb, isNotNull);
      expect(dPlugin.problems, isEmpty);

      // Both hung skins retry once and then record a timeout failure.
      final dHung1 = await container
          .read(pHung1.future)
          .timeout(const Duration(seconds: 2));
      final dHung2 = await container
          .read(pHung2.future)
          .timeout(const Duration(seconds: 2));
      expect(hung1Reads, 2);
      expect(hung2Reads, 2);
      expect(dHung1.problems, {'t.png': 'timeout'});
      expect(dHung2.problems, {'t.png': 'timeout'});
      final failures = container.read(skinDecodeFailuresProvider);
      expect(failures.isFailed(hung1), isTrue);
      expect(failures.isFailed(hung2), isTrue);
      expect(failures.isFailed(third), isFalse);

      subHung1.close();
      subHung2.close();
      subThird.close();
      subPlugin.close();
      await Future<void>.delayed(Duration.zero);
      expect(codec.live, 0);
    });

    test('timeout on first attempt followed by decode failure marks skin unreadable after retry', () async {
      final codec = FakeCodecFactory();
      final loader = _ScriptedLoader(
        codecFactory: codec.call,
        refusalFor: (call, _) => call == 1 ? 'timeout' : 'decode',
      );
      final s = _skin(1, readAsset: (_) async => pngBytes(16, 16));
      final container = makeContainer(
        skins: _CountingInstalledSkinSeekStyles(
          AsyncData(InstalledSkinSeekStyles([s])),
        ),
        loader: loader,
      );
      addTearDown(container.dispose);

      final provider = seekSkinStyleProvider(seekSkinStyleKey(s, 2));
      final sub = container.listen(provider, (_, _) {});
      final decoded = await container.read(provider.future);

      expect(loader.decodeCalls, 2);
      expect(decoded.problems, {'t.png': 'decode'});
      expect(container.read(skinDecodeFailuresProvider).isFailed(s), isTrue);
      sub.close();
    });
  });

  group('runtime decode failure set (truncated PNG after IHDR)', () {
    test('real PNG truncated after IHDR passes header, fails real decode, falls back without rebuilding installed list, and clears on version/sha/reinstall', () async {
      final validPng = await _validPngBytes();
      final truncated = _pngTruncatedAfterIhdr(validPng);
      expect(truncated.length, 33);
      final header = readImageHeader('t.png', truncated);
      expect(header.problem, isNull);
      expect((header.width, header.height), (2, 2));

      final id = _skinId(1);
      var brokenV1Reads = 0;
      final brokenV1 = _skin(
        1,
        version: 1,
        sha256: 'sha-broken',
        readAsset: (_) async {
          brokenV1Reads++;
          return truncated;
        },
      );

      final settings = MemorySettingsStore();
      await settings.write('playback.seek_bar_style', 'skin:$id');
      await settings.write('playback.seek_bar_fallback', 'skin:$id');
      final skins = _CountingInstalledSkinSeekStyles(
        AsyncData(InstalledSkinSeekStyles([brokenV1])),
      );
      // Uses the REAL SeekSkinLoader (real ui.instantiateImageCodec).
      final container = makeContainer(settings: settings, skins: skins);
      addTearDown(container.dispose);

      // Initial resolve sees healthy skin before decode runs.
      final before = container.read(resolvedSeekStyleProvider);
      expect(before.shownMain, DrawnSkin(brokenV1));
      expect(before.shownFallback, DrawnSkin(brokenV1));
      final buildsBefore = skins.builds;

      // Decode with the real codec fails on the truncated-after-IHDR PNG.
      final p1 = seekSkinStyleProvider(seekSkinStyleKey(brokenV1, 2));
      final sub1 = container.listen(p1, (_, _) {});
      final decoded1 = await container.read(p1.future);
      expect(decoded1.thumb, isNull);
      expect(decoded1.problems, {'t.png': 'decode'});

      // Installed skins list was NOT rebuilt (no rebuild loop).
      expect(skins.builds, buildsBefore);
      final failures = container.read(skinDecodeFailuresProvider);
      expect(failures.isFailed(brokenV1), isTrue);
      expect(brokenV1.effectiveUnreadable(failures), UnreadableReason.broken);

      // Resolver falls back: main -> Vạch, ★ -> Thanh phẳng; stored values kept.
      final after = container.read(resolvedSeekStyleProvider);
      expect(after.shownMain, const DrawnBuiltin(SeekBarStyle.bars));
      expect(after.unreadableSkinMain?.installId, id);
      expect(after.unreadableSkinMain?.unreadable, UnreadableReason.broken);
      expect(after.shownFallback, const DrawnBuiltin(SeekBarStyle.flat));
      expect(after.unreadableSkinFallback?.installId, id);
      expect(after.unreadableSkinFallback?.unreadable, UnreadableReason.broken);
      expect(settings.read('playback.seek_bar_style'), 'skin:$id');
      expect(settings.read('playback.seek_bar_fallback'), 'skin:$id');
      sub1.close();
      await Future<void>.delayed(Duration.zero);

      // Re-subscribing while already failed does not re-read or re-decode.
      final p1Again = seekSkinStyleProvider(seekSkinStyleKey(brokenV1, 2));
      final sub1Again = container.listen(p1Again, (_, _) {});
      final decoded1Again = await container.read(p1Again.future);
      expect(decoded1Again.thumb, isNull);
      expect(brokenV1Reads, 1);
      sub1Again.close();

      // Update to version 2 clears the failure set and decodes the fixed PNG.
      final fixedV2 = _skin(
        1,
        version: 2,
        sha256: 'sha-broken',
        readAsset: (_) async => validPng,
      );
      skins.emit([fixedV2]);
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
      expect(
        container.read(resolvedSeekStyleProvider).shownMain,
        DrawnSkin(fixedV2),
      );

      final p2 = seekSkinStyleProvider(seekSkinStyleKey(fixedV2, 2));
      final sub2 = container.listen(p2, (_, _) {});
      final decoded2 = await container.read(p2.future);
      expect(decoded2.thumb, isNotNull);
      expect(decoded2.problems, isEmpty);
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
      sub2.close();
      await Future<void>.delayed(Duration.zero);
      expect(decoded2.isDisposed, isTrue);

      // Re-fail on v2, then clear via new sha256 (same version).
      final brokenV2 = _skin(
        1,
        version: 2,
        sha256: 'sha-v2-bad',
        readAsset: (_) async => truncated,
      );
      skins.emit([brokenV2]);
      final p3 = seekSkinStyleProvider(seekSkinStyleKey(brokenV2, 2));
      final sub3 = container.listen(p3, (_, _) {});
      await container.read(p3.future);
      expect(
        container.read(skinDecodeFailuresProvider).isFailed(brokenV2),
        isTrue,
      );
      sub3.close();

      final reinstalledNewSha = _skin(
        1,
        version: 2,
        sha256: 'sha-v2-good',
        readAsset: (_) async => validPng,
      );
      skins.emit([reinstalledNewSha]);
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
      expect(
        container.read(resolvedSeekStyleProvider).shownMain,
        DrawnSkin(reinstalledNewSha),
      );

      // Stale failure from an older version must not enter an empty set or
      // overwrite an existing newer failure.
      container.read(skinDecodeFailuresProvider.notifier).markFailed(brokenV1);
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);

      container
          .read(skinDecodeFailuresProvider.notifier)
          .markFailed(reinstalledNewSha);
      expect(
        container.read(skinDecodeFailuresProvider).isFailed(reinstalledNewSha),
        isTrue,
      );
      container.read(skinDecodeFailuresProvider.notifier).markFailed(brokenV1);
      expect(
        container.read(skinDecodeFailuresProvider).isFailed(reinstalledNewSha),
        isTrue,
      );
      expect(
        container.read(skinDecodeFailuresProvider).byId[id],
        reinstalledNewSha.decodeStamp,
      );

      // Remove then reinstall with a new revision starts clean.
      skins.emit(const []);
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
      final reinstalledNewRev = _skin(
        1,
        version: 2,
        sha256: 'sha-v2-good',
        revision: 2,
        readAsset: (_) async => validPng,
      );
      skins.emit([reinstalledNewRev]);
      expect(
        container.read(resolvedSeekStyleProvider).shownMain,
        DrawnSkin(reinstalledNewRev),
      );
    });

    test('partial decode (valid thumb + truncated emitter) marks failure and disposes thumb on close', () async {
      final validPng = await _validPngBytes();
      final truncated = _pngTruncatedAfterIhdr(validPng);
      final s = _skin(
        1,
        spec: _spriteAndEmitterSpec,
        readAsset: (name) async => name == 't.png' ? validPng : truncated,
      );
      final container = makeContainer(
        skins: _CountingInstalledSkinSeekStyles(
          AsyncData(InstalledSkinSeekStyles([s])),
        ),
      );
      addTearDown(container.dispose);

      final provider = seekSkinStyleProvider(seekSkinStyleKey(s, 2));
      final sub = container.listen(provider, (_, _) {});
      final decoded = await container.read(provider.future);
      expect(decoded.thumb, isNotNull);
      expect(decoded.emitter, isNull);
      expect(decoded.problems, {'e.png': 'decode'});
      expect(container.read(skinDecodeFailuresProvider).isFailed(s), isTrue);

      sub.close();
      await Future<void>.delayed(Duration.zero);
      expect(decoded.isDisposed, isTrue);
      expect(decoded.thumb!.debugDisposed, isTrue);
    });

    test('asset reader throwing or returning null marks failure without AsyncError', () async {
      final throwing = _skin(
        1,
        readAsset: (_) =>
            Future<Uint8List?>.error(const FileSystemException('gone')),
      );
      final missing = _skin(2, readAsset: (_) async => null);
      final container = makeContainer(
        skins: _CountingInstalledSkinSeekStyles(
          AsyncData(InstalledSkinSeekStyles([throwing, missing])),
        ),
      );
      addTearDown(container.dispose);

      for (final s in [throwing, missing]) {
        final provider = seekSkinStyleProvider(seekSkinStyleKey(s, 2));
        final sub = container.listen(provider, (_, _) {});
        final decoded = await container.read(provider.future);
        expect(decoded.problems, {'t.png': 'missing'});
        expect(container.read(skinDecodeFailuresProvider).isFailed(s), isTrue);
        sub.close();
      }
    });

    test('corrupt Lottie asset marks failure in the failure set', () async {
      final s = _skin(
        1,
        spec: _lottieSpec,
        readAsset: (_) async => Uint8List.fromList(utf8.encode('{not json')),
      );
      final container = makeContainer(
        skins: _CountingInstalledSkinSeekStyles(
          AsyncData(InstalledSkinSeekStyles([s])),
        ),
      );
      addTearDown(container.dispose);

      final provider = seekSkinStyleProvider(seekSkinStyleKey(s, 2));
      final sub = container.listen(provider, (_, _) {});
      final decoded = await container.read(provider.future);
      expect(decoded.lottie, isNull);
      expect(decoded.problems, isNotEmpty);
      expect(container.read(skinDecodeFailuresProvider).isFailed(s), isTrue);
      sub.close();
    });

    test('renderSeekStyle renders a DrawnSkin with its own colours and decoded images', () async {
      final validPng = await _validPngBytes();
      final s = _skin(1, spec: _spriteSpec, readAsset: (_) async => validPng);
      final container = makeContainer(
        skins: _CountingInstalledSkinSeekStyles(
          AsyncData(InstalledSkinSeekStyles([s])),
        ),
      );
      addTearDown(container.dispose);

      final provider = seekSkinStyleProvider(seekSkinStyleKey(s, 2));
      final sub = container.listen(provider, (_, _) {});
      await container.read(provider.future);
      final asyncDecoded = container.read(provider);

      const distinctPageColour = ui.Color(0xFFDD2244);
      const skinPrimaryColour = ui.Color(0xFF112233);
      final draw = seekStyleDrawOf(
        DrawnSkin(s),
        container.read(seekStyleTuningProvider),
      );
      final rendered = renderSeekStyle(
        draw,
        paint: const SeekPaint(a: SeekBoxCustom(0xFFDD2244)),
        scheme: const ColorScheme.light(),
        decoded: asyncDecoded,
      );
      expect(rendered.skin, isNotNull);
      expect(rendered.skin!.skin.thumb, isNotNull);
      expect(rendered.colours?.a, skinPrimaryColour);
      expect(rendered.skin!.colours.track.a, skinPrimaryColour);
      expect(rendered.colours?.a, isNot(distinctPageColour));
      sub.close();
    });
  });

  group('stale results and concurrent dpr keys', () {
    test('late failure after installed list goes empty never enters failure set, and reinstall with new stamp starts clean', () async {
      final gate = Completer<Uint8List?>();
      var readStarted = false;
      final v1 = _skin(
        1,
        version: 1,
        sha256: 'sha-v1',
        revision: 1,
        readAsset: (_) {
          readStarted = true;
          return gate.future;
        },
      );
      final settings = MemorySettingsStore();
      await settings.write('playback.seek_bar_style', 'skin:${v1.installId}');
      final skins = _CountingInstalledSkinSeekStyles(
        AsyncData(InstalledSkinSeekStyles([v1])),
      );
      final container = makeContainer(
        settings: settings,
        skins: skins,
        loader: FakeCodecFactory().loader(),
      );
      addTearDown(container.dispose);
      expect(
        container.read(resolvedSeekStyleProvider).shownMain,
        DrawnSkin(v1),
      );

      final p1 = seekSkinStyleProvider(seekSkinStyleKey(v1, 2));
      final sub1 = container.listen(p1, (_, _) {});
      await until(
        () => readStarted,
        timeout: const Duration(seconds: 2),
        what: 'v1 read to start',
      );

      // Skin is removed while its decode is still in flight.
      skins.emit(const []);
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);

      // Old read then finishes with a missing asset.
      gate.complete(null);
      final d1 = await container.read(p1.future);
      expect(d1.problems, {'t.png': 'missing'});
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
      sub1.close();

      // Reinstall with a fresh revision starts clean.
      final reinstalled = _skin(
        1,
        version: 1,
        sha256: 'sha-v1',
        revision: 2,
        readAsset: (_) async => pngBytes(16, 16),
      );
      skins.emit([reinstalled]);
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
      expect(
        container.read(resolvedSeekStyleProvider).shownMain,
        DrawnSkin(reinstalled),
      );
    });

    test('late v1 failure never overwrites failed v2, including across loading and error refreshes', () async {
      final v1Gate = Completer<Uint8List?>();
      var v1ReadStarted = false;
      final v1 = _skin(
        1,
        version: 1,
        sha256: 'sha-v1',
        revision: 1,
        readAsset: (_) {
          v1ReadStarted = true;
          return v1Gate.future;
        },
      );
      final v2 = _skin(
        1,
        version: 2,
        sha256: 'sha-v2',
        revision: 2,
        readAsset: (_) async => null,
      );
      final skins = _CountingInstalledSkinSeekStyles(
        AsyncData(InstalledSkinSeekStyles([v1])),
      );
      final container = makeContainer(
        skins: skins,
        loader: FakeCodecFactory().loader(),
      );
      addTearDown(container.dispose);
      container.read(installedSkinSeekStylesProvider);

      // Keep v1 decode subscribed while updating to v2.
      final p1 = seekSkinStyleProvider(seekSkinStyleKey(v1, 2));
      final sub1 = container.listen(p1, (_, _) {});
      await until(
        () => v1ReadStarted,
        timeout: const Duration(seconds: 2),
        what: 'v1 read to start',
      );

      skins.emit([v2]);
      final p2 = seekSkinStyleProvider(seekSkinStyleKey(v2, 2));
      final sub2 = container.listen(p2, (_, _) {});
      await container.read(p2.future);
      expect(container.read(skinDecodeFailuresProvider).isFailed(v2), isTrue);

      // Late v1 failure completes: v2 stays failed and v1 is not added.
      v1Gate.complete(null);
      await container.read(p1.future);
      final afterV1 = container.read(skinDecodeFailuresProvider);
      expect(afterV1.isFailed(v2), isTrue);
      expect(afterV1.isFailed(v1), isFalse);
      expect(afterV1.byId, {v2.installId: v2.decodeStamp});

      // During a value-less loading or error refresh, retained snapshot still
      // rejects v1 and keeps v2 failed.
      skins.emitLoading();
      container.read(skinDecodeFailuresProvider.notifier).markFailed(v1);
      expect(container.read(skinDecodeFailuresProvider).isFailed(v2), isTrue);
      expect(container.read(skinDecodeFailuresProvider).byId, {
        v2.installId: v2.decodeStamp,
      });

      skins.emitError(StateError('refresh'));
      container.read(skinDecodeFailuresProvider.notifier).markFailed(v1);
      expect(container.read(skinDecodeFailuresProvider).isFailed(v2), isTrue);
      expect(container.read(skinDecodeFailuresProvider).byId, {
        v2.installId: v2.decodeStamp,
      });

      // When v2 returns after refresh, v2 is still failed.
      skins.emit([v2]);
      expect(container.read(skinDecodeFailuresProvider).isFailed(v2), isTrue);

      // A current-stamp failure completing during a value-less loading
      // refresh still records against the retained authoritative snapshot.
      final v3Gate = Completer<Uint8List?>();
      var v3ReadStarted = false;
      final v3 = _skin(
        1,
        version: 3,
        sha256: 'sha-v3',
        revision: 3,
        readAsset: (_) {
          v3ReadStarted = true;
          return v3Gate.future;
        },
      );
      skins.emit([v3]);
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
      final p3 = seekSkinStyleProvider(seekSkinStyleKey(v3, 2));
      final sub3 = container.listen(p3, (_, _) {});
      await until(
        () => v3ReadStarted,
        timeout: const Duration(seconds: 2),
        what: 'v3 read to start',
      );
      skins.emitLoading();
      v3Gate.complete(null);
      await container.read(p3.future);
      expect(container.read(skinDecodeFailuresProvider).isFailed(v3), isTrue);

      sub1.close();
      sub2.close();
      sub3.close();
    });

    test('concurrent dpr keys record failure in both completion orders', () async {
      // Order 1: failing key completes first, succeeding key completes second.
      {
        final gates = <Completer<Uint8List?>>[];
        final s = _skin(
          1,
          readAsset: (_) {
            final gate = Completer<Uint8List?>();
            gates.add(gate);
            return gate.future;
          },
        );
        final container = makeContainer(
          skins: _CountingInstalledSkinSeekStyles(
            AsyncData(InstalledSkinSeekStyles([s])),
          ),
          loader: FakeCodecFactory().loader(),
        );
        addTearDown(container.dispose);

        final p2 = seekSkinStyleProvider(seekSkinStyleKey(s, 2));
        final p3 = seekSkinStyleProvider(seekSkinStyleKey(s, 3));
        final sub2 = container.listen(p2, (_, _) {});
        final sub3 = container.listen(p3, (_, _) {});
        await until(
          () => gates.length == 2,
          timeout: const Duration(seconds: 2),
          what: 'both dpr reads to start (order 1)',
        );

        gates[0].complete(null);
        final d2 = await container.read(p2.future);
        expect(d2.problems, {'t.png': 'missing'});
        expect(container.read(skinDecodeFailuresProvider).isFailed(s), isTrue);

        gates[1].complete(pngBytes(16, 16));
        final d3 = await container.read(p3.future);
        expect(d3.thumb, isNotNull);
        expect(d3.problems, isEmpty);
        expect(container.read(skinDecodeFailuresProvider).isFailed(s), isTrue);

        sub2.close();
        sub3.close();
      }

      // Order 2: succeeding key completes first, failing key completes second.
      {
        final gates = <Completer<Uint8List?>>[];
        final s = _skin(
          1,
          readAsset: (_) {
            final gate = Completer<Uint8List?>();
            gates.add(gate);
            return gate.future;
          },
        );
        final container = makeContainer(
          skins: _CountingInstalledSkinSeekStyles(
            AsyncData(InstalledSkinSeekStyles([s])),
          ),
          loader: FakeCodecFactory().loader(),
        );
        addTearDown(container.dispose);

        final p2 = seekSkinStyleProvider(seekSkinStyleKey(s, 2));
        final p3 = seekSkinStyleProvider(seekSkinStyleKey(s, 3));
        final sub2 = container.listen(p2, (_, _) {});
        final sub3 = container.listen(p3, (_, _) {});
        await until(
          () => gates.length == 2,
          timeout: const Duration(seconds: 2),
          what: 'both dpr reads to start (order 2)',
        );

        gates[0].complete(pngBytes(16, 16));
        final d2 = await container.read(p2.future);
        expect(d2.thumb, isNotNull);
        expect(d2.problems, isEmpty);
        expect(container.read(skinDecodeFailuresProvider).isFailed(s), isFalse);

        gates[1].complete(null);
        final d3 = await container.read(p3.future);
        expect(d3.problems, {'t.png': 'missing'});
        expect(container.read(skinDecodeFailuresProvider).isFailed(s), isTrue);

        sub2.close();
        sub3.close();
      }
    });
  });
}
