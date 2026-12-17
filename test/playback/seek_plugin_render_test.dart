import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/waveform.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody/src/playback/ui/seek_bar_look.dart' show seekColoursOf;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, Color, ColorScheme, Theme, ThemeData;

import '../support/async_settle.dart';
import '../support/seek_bar_finders.dart';
import 'support/fake_skin_codec.dart';
import 'support/seek_style_fixtures.dart';
import 'support/ui_host.dart';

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

/// A waveform provider that counts how often it is started.
class _Waveform {
  _Waveform({this.status = WaveformStatus.ready});

  final WaveformStatus status;
  int started = 0;

  Override get override => waveformProvider.overrideWith((ref) async* {
    started++;
    final now = await ref.watch(nowPlayingProvider.future);
    yield WaveformView(
      entryId: now.entryId,
      levels: status == WaveformStatus.ready ? _levels : null,
      durationMs: 240000,
      status: status,
    );
  });
}

ColorScheme _scheme(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(PlaybackWaveformSeekBar))).colorScheme;

class _Rig {
  _Rig(this.host, this.installed, this.spy, this.waveform);

  final UiHost host;
  final FakeInstalledSeekStyles installed;
  final SkinSpy spy;
  final _Waveform waveform;
}

/// Pumps the bar with the sample plugins in [slugs] installed (null: the list
/// is still loading) and [more] overrides on top.
Future<_Rig> _pump(
  WidgetTester tester, {
  Iterable<String>? slugs,
  Iterable<InstalledSeekStyle>? styles,
  List<Override> more = const [],
  WaveformStatus status = WaveformStatus.ready,
}) async {
  final installed = FakeInstalledSeekStyles(styles ?? slugs?.map(sampleStyle));
  final spy = (await tester.runAsync(SkinSpy.create))!;
  final waveform = _Waveform(status: status);
  final host = await pumpWithPlayer(
    tester,
    const Align(child: PlaybackWaveformSeekBar()),
    seekStyles: installed,
    overrides: [_fourMinutes, waveform.override, spy.override, ...more],
  );
  await settleIo(tester);
  await tester.pump(const Duration(milliseconds: 300));
  return _Rig(host, installed, spy, waveform);
}

void main() {
  group('a wave plugin', () {
    testWidgets('draws on its base with its own colours, glow and skin', (
      tester,
    ) async {
      await _pump(tester, slugs: ['neon'], more: [mainStyleIs('neon')]);
      final bar = waveBar(tester);
      expect(bar.kind, KSeekKind.bars);
      expect(bar.look.density, KWaveDensity.loose);
      expect(bar.look.rest, KWaveRest.outline);
      expect(bar.look.played, KWavePlayed.gradient);
      expect(bar.look.feedback, KSeekFeedback.off);
      expect(
        bar.look.colors,
        const KSeekColors(a: Color(0xFFFF4FD8), b: Color(0xFF4FD8FF)),
      );
      expect(bar.look.glowSigma, 4);
      expect(bar.skin!.colours.track, bar.look.colors);
      expect(bar.skin!.skin.glowSigma, 4);
    });

    testWidgets('the user\'s override applies, a locked key never does', (
      tester,
    ) async {
      final id = 'plugin:${sampleId('neon')}';
      await _pump(
        tester,
        slugs: ['neon'],
        more: [
          mainStyleIs('neon'),
          tuningOf(id, {'density': 'dense', 'feedback': 'jelly'}),
        ],
      );
      final look = waveBar(tester).look;
      expect(look.density, KWaveDensity.dense);
      expect(look.feedback, KSeekFeedback.off, reason: 'locked by the plugin');
      expect(look.rest, KWaveRest.outline, reason: 'untouched: the origin');
    });

    testWidgets('decoded images become the skin emitter', (tester) async {
      await _pump(tester, slugs: ['firefly'], more: [mainStyleIs('firefly')]);
      final skin = waveBar(tester).skin!.skin;
      expect(skin.emitter, isNotNull);
      expect(skin.thumb, isNull, reason: 'firefly declares no thumb');
      expect(skin.glow, 12);
    });

    testWidgets('while its images decode the skin is drawn without them', (
      tester,
    ) async {
      final installed = FakeInstalledSeekStyles([sampleStyle('firefly')]);
      final host = await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        seekStyles: installed,
        overrides: [
          _fourMinutes,
          _Waveform().override,
          mainStyleIs('firefly'),
          // A decode that never ends.
          seekSkinNever,
        ],
      );
      expect(host, isNotNull);
      await settleIo(tester);
      final style = waveBar(tester).skin!;
      expect(style.skin.emitter, isNull);
      expect(style.skin.glow, 12, reason: 'the base skin keeps glow');
    });
  });

  group('colour source', () {
    testWidgets('"Màu của tôi" draws with the page colours and its fill', (
      tester,
    ) async {
      final id = 'plugin:${sampleId('neon')}';
      const paint = SeekPaint(
        mode: SeekPaintMode.solid,
        a: SeekBoxCustom(0xFF336699),
      );
      await _pump(
        tester,
        slugs: ['neon'],
        more: [
          mainStyleIs('neon'),
          tuningOf(id, {'colour': 'mine'}),
          startsAt(seekPaintProvider, seekPaintSetting, paint),
        ],
      );
      final bar = waveBar(tester);
      expect(bar.look.colors, seekColoursOf(paint, _scheme(tester)));
      expect(bar.look.played, KWavePlayed.single, reason: 'page Kiểu tô');
      expect(bar.look.glowSigma, 4, reason: 'the skin keeps its glow');
    });

    testWidgets('a plugin without colours follows the page, tints stay '
        'roles', (tester) async {
      const paint = SeekPaint(mode: SeekPaintMode.gradient);
      await _pump(
        tester,
        slugs: ['runner'],
        more: [
          mainStyleIs('runner'),
          startsAt(seekPaintProvider, seekPaintSetting, paint),
        ],
      );
      final scheme = _scheme(tester);
      final bar = flatBar(tester);
      expect(
        bar.look.colors,
        KSeekColors(a: scheme.primary, b: scheme.tertiary),
      );
      expect(bar.look.played, KFlatPlayed.gradient);
      expect(bar.skin!.colours.thumbTint, scheme.onSurface);
      expect(bar.skin!.skin.baseline, 0.8);
      expect(bar.skin!.skin.thumb, isA<KSpriteThumb>());
    });

    testWidgets('own colours: a tint uses the plugin colour', (tester) async {
      await _pump(tester, slugs: ['firefly'], more: [mainStyleIs('firefly')]);
      expect(
        waveBar(tester).skin!.colours.emitterTint,
        const Color(0xFFCCFF00),
      );
    });

    testWidgets('"Màu của tôi": a tint takes the page colour', (tester) async {
      final id = 'plugin:${sampleId('firefly')}';
      const paint = SeekPaint(a: SeekBoxCustom(0xFF336699));
      await _pump(
        tester,
        slugs: ['firefly'],
        more: [
          mainStyleIs('firefly'),
          tuningOf(id, {'colour': 'mine'}),
          startsAt(seekPaintProvider, seekPaintSetting, paint),
        ],
      );
      final page = seekColoursOf(paint, _scheme(tester))!;
      expect(waveBar(tester).skin!.colours.emitterTint, page.a);
    });

    testWidgets('a stored colour on a plugin without colours is ignored', (
      tester,
    ) async {
      final id = 'plugin:${sampleId('runner')}';
      await _pump(
        tester,
        slugs: ['runner'],
        more: [
          mainStyleIs('runner'),
          tuningOf(id, {'colour': 'mine'}),
        ],
      );
      final scheme = _scheme(tester);
      expect(
        flatBar(tester).look.colors,
        KSeekColors(a: scheme.primary, b: scheme.tertiary),
      );
    });
  });

  group('other bases', () {
    testWidgets('a flat plugin uses the flat host with its skin', (
      tester,
    ) async {
      await _pump(tester, slugs: ['snail'], more: [mainStyleIs('snail')]);
      final bar = flatBar(tester);
      expect(bar.look.thickness, KFlatThickness.thick);
      expect(bar.look.thumb, KSeekThumb.none, reason: 'locked: sprite thumb');
      expect(bar.skin!.skin.baseline, 0.72);
      expect(find.byType(KWaveformSeekBar), findsNothing);
    });

    testWidgets('a squiggle plugin uses the squiggle host with its skin', (
      tester,
    ) async {
      await _pump(tester, slugs: ['fish'], more: [mainStyleIs('fish')]);
      final bar = squiggleBar(tester);
      expect(bar.look.wavelength, KSquiggleWavelength.long);
      expect(bar.look.motion, KSquiggleMotion.drift);
      expect(bar.skin!.skin.baseline, 0.65);
    });
  });

  group('the waveform decoder', () {
    for (final (slug, runs) in [
      ('neon', 1),
      ('notes', 1),
      ('runner', 0),
      ('fish', 0),
    ]) {
      testWidgets('$slug starts it $runs time(s)', (tester) async {
        final rig = await _pump(
          tester,
          slugs: [slug],
          more: [mainStyleIs(slug)],
        );
        expect(rig.waveform.started, runs);
      });
    }

    testWidgets('a music squiggle plugin follows the levels', (tester) async {
      await _pump(tester, slugs: ['notes'], more: [mainStyleIs('notes')]);
      expect(squiggleBar(tester).look.motion, KSquiggleMotion.music);
      expect(squiggleBar(tester).levels, _levels);
    });
  });

  group('the stored style cannot be drawn', () {
    testWidgets('pending holds the band: nothing drawn, nothing decoded', (
      tester,
    ) async {
      final rig = await _pump(tester, more: [mainStyleIs('neon')]);
      expectNoSeekBar();
      expect(rig.waveform.started, 0);
      expect(rig.spy.built, isEmpty);
      rig.installed.emit([sampleStyle('neon')]);
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(waveBar(tester).skin, isNotNull);
      expect(rig.waveform.started, 1);
    });

    testWidgets('an unreadable plugin draws Vạch and stays the stored '
        'choice', (tester) async {
      final rig = await _pump(
        tester,
        styles: [sampleStyle('neon', unreadable: UnreadableReason.broken)],
        more: [mainStyleIs('neon')],
      );
      final bar = waveBar(tester);
      expect(bar.kind, KSeekKind.bars);
      expect(bar.skin, isNull);
      expect(bar.look.colors, isNull);
      expect(rig.spy.built, isEmpty, reason: 'no skin is decoded');
      expect(
        rig.host.container.read(seekStyleChoiceProvider),
        PluginSeekStyle(sampleId('neon')),
      );
    });

    testWidgets('removed while open: Vạch on the next frame, no exception', (
      tester,
    ) async {
      final rig = await _pump(
        tester,
        slugs: ['runner'],
        more: [mainStyleIs('runner')],
      );
      expect(find.byType(KFlatStyledSeekBar), findsOneWidget);
      rig.installed.emit(const []);
      await tester.pump();
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.byType(KFlatStyledSeekBar), findsNothing);
      expect(waveBar(tester).skin, isNull);
      expect(rig.spy.live, isEmpty, reason: 'its skin is released');
    });
  });

  group('skin lifetime', () {
    testWidgets('changing the style releases the old skin', (tester) async {
      final rig = await _pump(
        tester,
        slugs: ['neon', 'runner'],
        more: [mainStyleIs('runner')],
      );
      expect(rig.spy.live, [sampleId('runner')]);
      await rig.host.container
          .read(seekStyleChoiceProvider.notifier)
          .set(PluginSeekStyle(sampleId('neon')));
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(rig.spy.live, [sampleId('neon')]);
      expect(rig.spy.disposed.map((k) => k.style.installId), [
        sampleId('runner'),
      ]);
    });

    testWidgets('a built-in style decodes nothing', (tester) async {
      final rig = await _pump(tester, slugs: ['neon']);
      expect(rig.spy.built, isEmpty);
      expect(waveBar(tester).skin, isNull);
    });
  });

  group('★ plugin', () {
    testWidgets('a flat ★ plugin is drawn in its skin layer, with its own '
        'options', (tester) async {
      final rig = await _pump(
        tester,
        slugs: ['snail'],
        status: WaveformStatus.none,
        more: [starIs('snail')],
      );
      final track = fallbackFlat(tester);
      expect(track.look.thickness, KFlatThickness.thick);
      expect(
        track.look.colors,
        const KSeekColors(a: Color(0xFF9CCF8C), b: Color(0xFF9CCF8C)),
      );
      expect(skinLayers, findsOneWidget);
      expect(
        tester.getSize(skinLayers),
        tester.getSize(find.byType(KWaveformSeekBar)),
      );
      expect(tester.widget<KSeekSkinLayer>(skinLayers).inset, seekInset);
      expect(rig.spy.live, [sampleId('snail')]);
    });

    testWidgets('a squiggle ★ plugin drifts even with music motion', (
      tester,
    ) async {
      await _pump(
        tester,
        slugs: ['notes'],
        status: WaveformStatus.none,
        more: [starIs('notes')],
      );
      expect(fallbackSquiggle(tester).look.motion, KSquiggleMotion.drift);
      expect(skinLayers, findsOneWidget);
    });

    testWidgets('a wave plugin cannot be the ★: Thanh phẳng, no skin', (
      tester,
    ) async {
      final rig = await _pump(
        tester,
        slugs: ['neon'],
        status: WaveformStatus.none,
        more: [starIs('neon')],
      );
      expect(fallbackFlat(tester).look.colors, isNull);
      expect(skinLayers, findsNothing);
      expect(rig.spy.built, isEmpty);
    });

    testWidgets('an unreadable ★ plugin is Thanh phẳng', (tester) async {
      await _pump(
        tester,
        styles: [sampleStyle('snail', unreadable: UnreadableReason.broken)],
        status: WaveformStatus.none,
        more: [starIs('snail')],
      );
      expect(fallbackFlat(tester).look.colors, isNull);
      expect(skinLayers, findsNothing);
    });

    testWidgets('a wave plugin main keeps its overlay over the ★ plugin', (
      tester,
    ) async {
      final rig = await _pump(
        tester,
        slugs: ['neon', 'snail'],
        status: WaveformStatus.none,
        more: [mainStyleIs('neon'), starIs('snail')],
      );
      expect(waveBar(tester).skin, isNotNull);
      expect(fallbackFlat(tester).look.thickness, KFlatThickness.thick);
      // The wave bar's own layer and the ★'s.
      expect(skinLayers, findsNWidgets(2));
      expect(
        rig.spy.live..sort(),
        [sampleId('neon'), sampleId('snail')]..sort(),
      );
      // Paint order: the ★ sits in the main layer's underlay, the first child
      // of its stack, so everything the main overlay draws lands above it.
      final main = skinLayers.first;
      final star = skinLayers.last;
      final underlay = find.descendant(
        of: main,
        matching: find.byKey(waveformFallbackKey),
      );
      expect(underlay, findsOneWidget);
      expect(find.descendant(of: underlay, matching: star), findsOneWidget);
      final stack = find
          .descendant(of: main, matching: find.byType(Stack))
          .first;
      final children = tester.widget<Stack>(stack).children;
      expect(children.length, greaterThan(1));
      expect(
        find.descendant(of: find.byWidget(children.first), matching: star),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byWidget(children.last), matching: star),
        findsNothing,
      );
    });

    testWidgets('a flat main never decodes the ★ skin', (tester) async {
      final rig = await _pump(
        tester,
        slugs: ['runner', 'snail'],
        more: [mainStyleIs('runner'), starIs('snail')],
      );
      expect(rig.spy.live, [sampleId('runner')]);
    });

    testWidgets('a pending ★ draws nothing while the song has no waveform', (
      tester,
    ) async {
      await _pump(tester, status: WaveformStatus.none, more: [starIs('snail')]);
      expect(find.byType(KFlatSeekTrack), findsNothing);
      expect(find.byType(KSquiggleTrack), findsNothing);
    });
  });

  group('render cache', () {
    testWidgets(
      'reuses main and ★ KSeekSkinStyle across position ticks and rebuilds '
      'when paint, scheme, draw, skin settle, or disposal changes',
      (tester) async {
        final positions = StreamController<PlaybackPosition>.broadcast();
        addTearDown(positions.close);
        final brightness = ValueNotifier<Brightness>(Brightness.light);
        addTearDown(brightness.dispose);
        final mainCompleter = Completer<DecodedSkin>();
        final starCompleter = Completer<DecodedSkin>();
        final mainId = sampleId('firefly');
        final starId = sampleId('snail');

        final installed = FakeInstalledSeekStyles([
          sampleStyle('firefly'),
          sampleStyle('snail'),
        ]);
        final host = await pumpWithPlayer(
          tester,
          ValueListenableBuilder<Brightness>(
            valueListenable: brightness,
            builder: (context, b, child) => Theme(
              data: ThemeData(
                colorScheme: ColorScheme.fromSeed(
                  seedColor: const Color(0xFF336699),
                  brightness: b,
                ),
              ),
              child: child!,
            ),
            child: const Align(child: PlaybackWaveformSeekBar()),
          ),
          seekStyles: installed,
          overrides: [
            playbackPositionProvider.overrideWith((ref) => positions.stream),
            _Waveform(status: WaveformStatus.none).override,
            mainStyleIs('firefly'),
            starIs('snail'),
            seekSkinProvider.overrideWith((ref, key) {
              if (key.style.installId == mainId) return mainCompleter.future;
              if (key.style.installId == starId) return starCompleter.future;
              return Future.value(DecodedSkin());
            }),
          ],
        );

        positions.add(
          const PlaybackPosition(
            entryId: 1,
            position: Duration(seconds: 10),
            duration: Duration(minutes: 4),
          ),
        );
        await settleIo(tester);
        await tester.pump();

        // While skins are loading, position ticks keep identical base styles.
        final mainLoading = waveBar(tester).skin!;
        final starLoading = waveBar(tester).fallbackSkin!;
        expect(mainLoading.skin.emitter, isNull);
        expect(starLoading.skin.thumb, isNull);

        positions.add(
          const PlaybackPosition(
            entryId: 1,
            position: Duration(seconds: 11),
            duration: Duration(minutes: 4),
          ),
        );
        await tester.pump();
        expect(waveBar(tester).position, const Duration(seconds: 11));
        expect(identical(waveBar(tester).skin, mainLoading), isTrue);
        expect(identical(waveBar(tester).fallbackSkin, starLoading), isTrue);

        // Skin settle (loading -> data) produces new instances.
        final mainEmitter = (await tester.runAsync(makeTestImage))!;
        final starThumb = (await tester.runAsync(makeTestImage))!;
        final mainDecoded = DecodedSkin(emitter: mainEmitter);
        final starDecoded = DecodedSkin(thumb: starThumb);
        addTearDown(mainDecoded.dispose);
        addTearDown(starDecoded.dispose);

        mainCompleter.complete(mainDecoded);
        await settleIo(tester);
        await tester.pump();
        final mainSettled = waveBar(tester).skin!;
        expect(identical(mainSettled, mainLoading), isFalse);
        expect(mainSettled.skin.emitter, isNotNull);
        expect(identical(waveBar(tester).fallbackSkin, starLoading), isTrue);

        starCompleter.complete(starDecoded);
        await settleIo(tester);
        await tester.pump();
        final starSettled = waveBar(tester).fallbackSkin!;
        expect(identical(starSettled, starLoading), isFalse);
        expect(starSettled.skin.thumb, isNotNull);

        // Two position ticks with settled skins reuse exact instances.
        positions.add(
          const PlaybackPosition(
            entryId: 1,
            position: Duration(seconds: 12),
            duration: Duration(minutes: 4),
          ),
        );
        await tester.pump();
        expect(waveBar(tester).position, const Duration(seconds: 12));
        expect(identical(waveBar(tester).skin, mainSettled), isTrue);
        expect(identical(waveBar(tester).fallbackSkin, starSettled), isTrue);

        // Changing paint produces new instances.
        await host.container
            .read(seekPaintProvider.notifier)
            .set(
              const SeekPaint(
                mode: SeekPaintMode.solid,
                a: SeekBoxCustom(0xFF112233),
              ),
            );
        await tester.pump();
        final mainAfterPaint = waveBar(tester).skin!;
        final starAfterPaint = waveBar(tester).fallbackSkin!;
        expect(identical(mainAfterPaint, mainSettled), isFalse);
        expect(identical(starAfterPaint, starSettled), isFalse);

        // Changing theme scheme produces new instances.
        brightness.value = Brightness.dark;
        await tester.pump();
        final mainAfterTheme = waveBar(tester).skin!;
        final starAfterTheme = waveBar(tester).fallbackSkin!;
        expect(identical(mainAfterTheme, mainAfterPaint), isFalse);
        expect(identical(starAfterTheme, starAfterPaint), isFalse);

        // Changing main draw only (colour source) with the same plugin,
        // decoded skin, paint and scheme rebuilds only the main render.
        await host.container
            .read(seekStyleTuningProvider.notifier)
            .update(
              (t) => t.withEntry('plugin:$mainId', const {'colour': 'mine'}),
            );
        await tester.pump();
        final mainAfterDraw = waveBar(tester).skin!;
        expect(identical(mainAfterDraw, mainAfterTheme), isFalse);
        expect(
          identical(mainAfterDraw.skin.emitter!.image, mainEmitter),
          isTrue,
        );
        expect(identical(waveBar(tester).fallbackSkin, starAfterTheme), isTrue);

        // Changing ★ draw only (colour source) rebuilds only the ★ render.
        await host.container
            .read(seekStyleTuningProvider.notifier)
            .update(
              (t) => t.withEntry('plugin:$starId', const {'colour': 'mine'}),
            );
        await tester.pump();
        final starAfterDraw = waveBar(tester).fallbackSkin!;
        expect(identical(starAfterDraw, starAfterTheme), isFalse);
        expect(
          identical(
            (starAfterDraw.skin.thumb! as KSpriteThumb).image,
            starThumb,
          ),
          isTrue,
        );
        expect(identical(waveBar(tester).skin, mainAfterDraw), isTrue);

        // Disposing the decoded skin prevents reusing the cached render.
        mainDecoded.dispose();
        positions.add(
          const PlaybackPosition(
            entryId: 1,
            position: Duration(seconds: 13),
            duration: Duration(minutes: 4),
          ),
        );
        await tester.pump();
        final mainAfterDispose = waveBar(tester).skin!;
        expect(identical(mainAfterDispose, mainAfterDraw), isFalse);
        expect(mainAfterDispose.skin.emitter, isNull);
        expect(identical(waveBar(tester).fallbackSkin, starAfterDraw), isTrue);
      },
    );
  });
}
