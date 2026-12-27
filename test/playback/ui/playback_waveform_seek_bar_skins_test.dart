import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_skin_random.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/domain/waveform.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../plugins/fixtures/image_bytes.dart';
import '../../support/async_settle.dart';
import '../../support/seek_bar_finders.dart';
import '../support/fake_skin_codec.dart';
import '../support/seek_style_fixtures.dart' show FakeInstalledSeekStyles;
import '../support/ui_host.dart';

String _skinId(int n) => 'skin-${n.toRadixString(16).padLeft(32, '0')}';

final _levels = Uint8List.fromList(List.generate(120, (i) => (i * 7) % 256));

final _fourMinutes = playbackPositionProvider.overrideWith(
  (ref) => Stream.value(
    const PlaybackPosition(
      entryId: 1,
      position: Duration(seconds: 10),
      duration: Duration(minutes: 4),
    ),
  ),
);

Override _waveformReady() => waveformProvider.overrideWith((ref) async* {
  final now = await ref.watch(nowPlayingProvider.future);
  yield WaveformView(
    entryId: now.entryId,
    levels: _levels,
    durationMs: 240000,
    status: WaveformStatus.ready,
  );
});

const _neonWaveSpec = SeekbarSpec(
  track: WaveTrack(kind: WaveKind.bars, color: WaveColor.grad),
  primary: SkinRgbColor(0xFF4FD8),
  secondary: SkinRgbColor(0x4FD8FF),
  glow: 4,
  thumb: SpriteThumb(
    image: 'assets/t.png',
    width: 16,
    height: 16,
    anchorX: 0.5,
    anchorY: 0.5,
  ),
);

const _flatSkinSpec = SeekbarSpec(
  track: FlatTrack(),
  primary: SkinRgbColor(0x22CC88),
  thumb: SpriteThumb(
    image: 'assets/flat.png',
    width: 16,
    height: 16,
    anchorX: 0.5,
    anchorY: 0.5,
  ),
);

const _squiggleSkinSpec = SeekbarSpec(
  track: SquigTrack(),
  primary: SkinRgbColor(0xFF8800),
  thumb: SpriteThumb(
    image: 'assets/squig.png',
    width: 16,
    height: 16,
    anchorX: 0.5,
    anchorY: 0.5,
  ),
);

InstalledSkinSeekStyle _skin(
  int n, {
  required String name,
  required SeekbarSpec spec,
  SkinAssetReader? readAsset,
  UnreadableReason? unreadable,
}) => InstalledSkinSeekStyle(
  installId: _skinId(n),
  name: name,
  version: 1,
  sha256: 'sha-$n',
  revision: 1,
  spec: spec,
  readAsset: readAsset,
  unreadable: unreadable,
);

const _followingFlatSpec = SeekbarSpec(
  track: FlatTrack(),
  thumb: SpriteThumb(
    image: 'assets/flat.png',
    width: 16,
    height: 16,
    anchorX: 0.5,
    anchorY: 0.5,
    pulse: 0.3,
  ),
);

const _pulsingWaveSpec = SeekbarSpec(
  track: WaveTrack(kind: WaveKind.bars, color: WaveColor.grad),
  thumb: SpriteThumb(
    image: 'assets/t.png',
    width: 16,
    height: 16,
    anchorX: 0.5,
    anchorY: 0.5,
    pulse: 0.3,
  ),
);

const _particleWaveSpec = SeekbarSpec(
  track: WaveTrack(kind: WaveKind.bars, color: WaveColor.grad),
  thumb: SpriteThumb(
    image: 'assets/t.png',
    width: 16,
    height: 16,
    anchorX: 0.5,
    anchorY: 0.5,
  ),
  emitter: SeekbarEmitter(
    image: 'assets/p.png',
    width: 8,
    height: 8,
    rate: 4,
    lifeMin: 1,
    lifeMax: 2,
    velocityXMin: -10,
    velocityXMax: 10,
    velocityYMin: -20,
    velocityYMax: -10,
    followMusic: true,
  ),
);

void main() {
  for (final (name, spec) in [
    ('a pulsing thumb', _pulsingWaveSpec),
    ('particles that follow the music', _particleWaveSpec),
  ]) {
    testWidgets('a wave skin with $name gets every report', (tester) async {
      final reports = StreamController<PlaybackPosition>.broadcast();
      addTearDown(reports.close);
      final skin = _skin(
        5,
        name: 'Wave',
        spec: spec,
        readAsset: (_) async => pngBytes(16, 16),
      );
      final host = await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        play: false,
        seekStyles: FakeInstalledSeekStyles([skin]),
        overrides: [
          playbackPositionProvider.overrideWith((ref) => reports.stream),
          _waveformReady(),
          seekSkinLoaderProvider.overrideWithValue(FakeCodecFactory().loader()),
        ],
      );
      await host.container
          .read(seekStyleChoiceProvider.notifier)
          .set(SkinSeekStyle(skin.installId));
      await settleIo(tester);
      Future<void> report(int ms) async {
        reports.add(
          PlaybackPosition(
            entryId: 1,
            position: Duration(milliseconds: ms),
            duration: const Duration(minutes: 4),
          ),
        );
        await tester.pump();
        await tester.pump();
      }

      await report(10000);
      await pumpUntil(
        tester,
        () => waveBar(tester).skin?.skin.thumb != null,
        what: 'the wave skin decoded',
      );
      // 20 ms is far under a pixel of the window on four minutes.
      await report(10020);
      expect(waveBar(tester).position, const Duration(milliseconds: 10020));
    });
  }

  testWidgets('a flat skin reads the waveform only when it follows the music', (
    tester,
  ) async {
    for (final (seekbar, reads) in [
      (_flatSkinSpec, false),
      (_followingFlatSpec, true),
    ]) {
      final skin = _skin(
        4,
        name: 'Flat',
        spec: seekbar,
        readAsset: (_) async => pngBytes(16, 16),
      );
      await tester.pumpWidget(const SizedBox());
      final host = await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        seekStyles: FakeInstalledSeekStyles([skin]),
        overrides: [
          _fourMinutes,
          _waveformReady(),
          seekSkinLoaderProvider.overrideWithValue(FakeCodecFactory().loader()),
        ],
      );
      await host.container
          .read(seekStyleChoiceProvider.notifier)
          .set(SkinSeekStyle(skin.installId));
      await settleIo(tester);
      final bar = tester.widget<KFlatStyledSeekBar>(
        find.byType(KFlatStyledSeekBar),
      );
      // The default style read it before; only a watched one is still alive.
      await tester.pump();
      // ignore: deprecated_member_use -- riverpod 3.5 has no `.exist` yet
      expect(host.container.exists(waveformProvider), reads);
      expect(bar.levels, reads ? _levels : null);
    }
  });

  testWidgets(
    'Now Playing resolves a skin:<installId> ref, decodes its assets, and falls back when unreadable',
    (tester) async {
      final codec = FakeCodecFactory();
      final requested = <String>[];
      final neon = _skin(
        1,
        name: 'Neon',
        spec: _neonWaveSpec,
        readAsset: (name) async {
          requested.add(name);
          return pngBytes(16, 16);
        },
      );
      final skins = FakeInstalledSeekStyles([neon]);

      final host = await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        seekStyles: skins,
        overrides: [
          _fourMinutes,
          _waveformReady(),
          seekSkinLoaderProvider.overrideWithValue(codec.loader()),
        ],
      );
      await host.container
          .read(seekStyleChoiceProvider.notifier)
          .set(SkinSeekStyle(neon.installId));
      await settleIo(tester);
      await pumpUntil(
        tester,
        () => waveBar(tester).skin?.skin.thumb != null,
        what: 'skin thumb image decoded into KWaveformSeekBar',
      );

      final bar = waveBar(tester);
      expect(requested, ['t.png']);
      expect(
        bar.look.colors,
        const KSeekColors(a: Color(0xFFFF4FD8), b: Color(0xFF4FD8FF)),
      );
      expect(bar.look.glowSigma, 2);
      expect(bar.skin?.skin.thumb, isNotNull);

      // Marking the skin unreadable falls back to built-in Bars without skin.
      skins.emit([neon.withUnreadable(UnreadableReason.broken)]);
      await tester.pump();
      final fallbackBar = waveBar(tester);
      expect(fallbackBar.kind, KSeekKind.bars);
      expect(fallbackBar.skin, isNull);
      expect(
        host.container.read(seekStyleChoiceProvider),
        SkinSeekStyle(neon.installId),
      );
    },
  );

  testWidgets(
    'random mode drives the main seek bar across a track change and watches seekRandomSkinPreloadProvider',
    (tester) async {
      final codec = FakeCodecFactory();
      final readLog = <String>[];
      final skinA = _skin(
        1,
        name: 'AlphaFlat',
        spec: _flatSkinSpec,
        readAsset: (name) async {
          readLog.add('A:$name');
          return pngBytes(16, 16);
        },
      );
      final skinB = _skin(
        2,
        name: 'BetaSquiggle',
        spec: _squiggleSkinSpec,
        readAsset: (name) async {
          readLog.add('B:$name');
          return pngBytes(16, 16);
        },
      );
      final skins = FakeInstalledSeekStyles([skinA, skinB]);

      final pairNotifier = ValueNotifier<SeekRandomQueuePair>(
        const SeekRandomQueuePair(currentEntry: 1, nextEntry: 2),
      );
      addTearDown(pairNotifier.dispose);

      // Always pick index 0 from eligible list:
      // - entry 1 picks skinA (index 0 of [skinA, skinB])
      // - next (entry 2) excludes skinA, picks skinB (index 0 of [skinB])
      final host = await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        seekStyles: skins,
        overrides: [
          _fourMinutes,
          _waveformReady(),
          seekSkinLoaderProvider.overrideWithValue(codec.loader()),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          seekRandomQueuePairProvider.overrideWith((ref) {
            void onPair() => ref.invalidateSelf();
            pairNotifier.addListener(onPair);
            ref.onDispose(() => pairNotifier.removeListener(onPair));
            return pairNotifier.value;
          }),
        ],
      );
      await host.container
          .read(seekRandomStateProvider.notifier)
          .setEnabled(true);
      await settleIo(tester);

      // Entry 1 shows flat skin A, AND preload already decoded next skin B!
      await pumpUntil(
        tester,
        () =>
            readLog.contains('A:flat.png') &&
            readLog.contains('B:squig.png') &&
            find.byType(KFlatStyledSeekBar).evaluate().isNotEmpty,
        what: 'current skin A drawn and next skin B preloaded',
      );
      expect(find.byType(KFlatStyledSeekBar), findsOneWidget);
      expect(find.byType(KSquiggleSeekBar), findsNothing);
      expect(readLog, containsAll(['A:flat.png', 'B:squig.png']));

      // Track changes to entry 2 -> main bar switches immediately to preloaded
      // squiggle skin B without decoding B a second time!
      final readsBeforeSwitch = readLog.where((e) => e == 'B:squig.png').length;
      pairNotifier.value = const SeekRandomQueuePair(
        currentEntry: 2,
        nextEntry: 3,
      );
      await tester.pump();
      await pumpUntil(
        tester,
        () => find.byType(KSquiggleSeekBar).evaluate().isNotEmpty,
        what: 'main seek bar switches to squiggle skin B on track change',
      );
      final squig = tester.widget<KSquiggleSeekBar>(
        find.byType(KSquiggleSeekBar),
      );
      expect(squig.skin?.skin.thumb, isNotNull);
      expect(
        readLog.where((e) => e == 'B:squig.png').length,
        readsBeforeSwitch,
        reason: 'preloaded skin B is promoted without re-decoding',
      );

      // Unmounting Now Playing releases the autoDispose preload subscriptions.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: host.container,
          child: const SizedBox.shrink(),
        ),
      );
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(codec.live, 0);
    },
  );

  testWidgets(
    'Now Playing draws decoded sprite ★ fallback when wave main has no waveform, and removing active skin falls back to Bars',
    (tester) async {
      final codec = FakeCodecFactory();
      final flatStar = _skin(
        3,
        name: 'StarFlat',
        spec: _flatSkinSpec,
        readAsset: (_) async => pngBytes(16, 16),
      );
      final skins = FakeInstalledSeekStyles([flatStar]);

      final host = await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        seekStyles: skins,
        overrides: [
          _fourMinutes,
          waveformProvider.overrideWith(
            (_) => Stream.value(
              const WaveformView(entryId: 1, status: WaveformStatus.none),
            ),
          ),
          seekSkinLoaderProvider.overrideWithValue(codec.loader()),
        ],
      );
      await host.container
          .read(seekFallbackChoiceProvider.notifier)
          .set(SkinFallback(flatStar.installId));
      await settleIo(tester);
      await pumpUntil(
        tester,
        () =>
            find.byType(KFlatSeekTrack).evaluate().isNotEmpty &&
            waveBar(tester).fallbackSkin?.skin.thumb != null,
        what: 'decoded sprite ★ fallback rendered on KWaveformSeekBar',
      );
      expect(waveBar(tester).fallbackSkin?.skin.thumb, isNotNull);
      expect(fallbackFlat(tester).look.colors?.a, const Color(0xFF22CC88));

      // Switch main style to flatStar, then remove it from installed skins ->
      // Now Playing falls back to built-in Bars without skin.
      await host.container
          .read(seekStyleChoiceProvider.notifier)
          .set(SkinSeekStyle(flatStar.installId));
      await tester.pump();
      expect(find.byType(KFlatStyledSeekBar), findsOneWidget);

      skins.emit(const []);
      await tester.pump();
      expect(find.byType(KFlatStyledSeekBar), findsNothing);
      final fallbackBar = waveBar(tester);
      expect(fallbackBar.kind, KSeekKind.bars);
      expect(fallbackBar.skin, isNull);
    },
  );

  testWidgets(
    'random built-in pick draws that built-in with its tuning and never decodes skin assets',
    (tester) async {
      final codec = FakeCodecFactory();
      final readLog = <String>[];
      final skinA = _skin(
        1,
        name: 'AlphaFlat',
        spec: _flatSkinSpec,
        readAsset: (name) async {
          readLog.add('A:$name');
          return pngBytes(16, 16);
        },
      );
      final skins = FakeInstalledSeekStyles([skinA]);

      // Pool with 1 skin + 7 built-ins (starting from default Bars excluded):
      // candidates = [skinA (0), dots (1), line (2), mirror (3), squiggle (4), strands (5), flat (6)].
      // Index 4 picks squiggle as current; next excludes squiggle and index 5 picks flat.
      var pickCall = 0;
      final host = await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        seekStyles: skins,
        overrides: [
          _fourMinutes,
          _waveformReady(),
          seekSkinLoaderProvider.overrideWithValue(codec.loader()),
          seekSkinRandomPickProvider.overrideWithValue(
            (_) => pickCall++ == 0 ? 4 : 5,
          ),
          seekRandomQueuePairProvider.overrideWithValue(
            const SeekRandomQueuePair(currentEntry: 1, nextEntry: 2),
          ),
        ],
      );

      // Apply custom tuning to Squiggle before turning random on.
      await host.container
          .read(seekStyleTuningProvider.notifier)
          .update(
            (t) => t
                .withValue('squiggle', 'amplitude', 'high')
                .withValue('squiggle', 'wavelength', 'long')
                .withValue('squiggle', 'motion', 'still')
                .withValue('squiggle', 'thumb', 'dot'),
          );
      await host.container
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(true)
          .persisted;
      expect(
        await host.container
            .read(seekRandomStateProvider.notifier)
            .setEnabled(true),
        isTrue,
      );
      await settleIo(tester);

      expect(
        host.container.read(seekRandomStyleProvider),
        const DrawnBuiltin(SeekBarStyle.squiggle),
      );
      expect(
        host.container.read(seekRandomStateProvider).next,
        isA<DrawnBuiltin>(),
      );

      final squig = tester.widget<KSquiggleSeekBar>(
        find.byType(KSquiggleSeekBar),
      );
      expect(squig.skin, isNull);
      expect(squig.look.amplitude, KSquiggleAmplitude.high);
      expect(squig.look.wavelength, KSquiggleWavelength.long);
      expect(squig.look.motion, KSquiggleMotion.still);
      expect(squig.look.thumb, KSeekThumb.dot);
      expect(readLog, isEmpty);
      expect(codec.live, 0);
    },
  );

  testWidgets('another skin over a scene mid-play frees the scene pictures', (
    tester,
  ) async {
    final codec = FakeCodecFactory();
    final scene = _skin(
      1,
      name: 'Lanterns',
      spec: const SeekbarSpec(
        track: SceneTrack(
          rest: 'assets/r.png',
          played: 'assets/p.png',
          tileWidth: 112,
        ),
      ),
      readAsset: (_) async => pngBytes(112, 72),
    );
    final flat = _skin(
      2,
      name: 'Plain',
      spec: const SeekbarSpec(track: FlatTrack()),
    );
    final host = await pumpWithPlayer(
      tester,
      const Align(child: PlaybackWaveformSeekBar()),
      seekStyles: FakeInstalledSeekStyles([scene, flat]),
      overrides: [
        _fourMinutes,
        _waveformReady(),
        seekSkinLoaderProvider.overrideWithValue(codec.loader()),
      ],
    );
    final choice = host.container.read(seekStyleChoiceProvider.notifier);
    KSeekSkinStyle? drawn() {
      final bar = find.byType(KFlatStyledSeekBar);
      return bar.evaluate().isEmpty
          ? null
          : tester.widget<KFlatStyledSeekBar>(bar).skin;
    }

    await choice.set(SkinSeekStyle(scene.installId));
    await settleIo(tester);
    await pumpUntil(
      tester,
      () => drawn()?.skin.scene != null,
      what: 'the scene pictures on the bar',
    );
    final pictures = drawn()!.skin.scene!;

    await choice.set(SkinSeekStyle(flat.installId));
    await settleIo(tester);
    await pumpUntil(
      tester,
      () => pictures.rest.debugDisposed && pictures.played.debugDisposed,
      what: 'the scene pictures disposed',
    );
    expect(drawn()!.skin.scene, isNull);
    expect(tester.takeException(), isNull);
  });
}
