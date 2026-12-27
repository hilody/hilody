import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Theme;
import 'package:flutter_riverpod/flutter_riverpod.dart' show NotifierProvider;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/seek_bar_options.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_tuning.dart';
import 'package:hilody/src/playback/domain/waveform.dart';
import 'package:hilody/src/playback/ui/seek_bar_look.dart' show seekColoursOf;
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'support/ui_host.dart';
import '../support/seek_bar_finders.dart';

import '../support/async_settle.dart';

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
class _CountingWaveform {
  _CountingWaveform({this.status = WaveformStatus.ready});

  /// What the provider reports for the playing entry.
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

/// A setting notifier that starts at [initial] instead of the stored value.
class _Starts<T> extends SettingNotifier<T> {
  _Starts(super.setting, this.initial);

  final T initial;

  @override
  T build() => initial;
}

Override _startsAt<T>(
  NotifierProvider<SettingNotifier<T>, T> provider,
  Setting<T> setting,
  T initial,
) => provider.overrideWith(() => _Starts<T>(setting, initial));

/// A tuning notifier that starts at [initial] instead of the stored value.
class _StartsTuning extends SeekStyleTuningNotifier {
  _StartsTuning(this.initial);

  final SeekStyleTuning initial;

  @override
  SeekStyleTuning build() => initial;
}

/// The tuning of style [id] holding [options] (what differs from the origin).
Override _tuned(String id, Map<String, Object?> options) {
  var tuning = SeekStyleTuning.empty;
  for (final e in options.entries) {
    tuning = tuning.withValue(id, e.key, e.value! as String);
  }
  return seekStyleTuningProvider.overrideWith(() => _StartsTuning(tuning));
}

void main() {
  testWidgets('waveform style listens to the waveform and draws its levels', (
    tester,
  ) async {
    final waveform = _CountingWaveform();
    await pumpWithPlayer(
      tester,
      const Align(child: PlaybackWaveformSeekBar()),
      overrides: [_fourMinutes, waveform.override],
    );
    await settleIo(tester);
    expect(waveform.started, 1);
    expect(waveBar(tester).levels, isNotNull);
  });

  testWidgets('mounted flat from the start, the waveform is never started', (
    tester,
  ) async {
    final waveform = _CountingWaveform();
    await pumpWithPlayer(
      tester,
      const Align(child: PlaybackWaveformSeekBar()),
      overrides: [
        _fourMinutes,
        waveform.override,
        _startsAt(
          seekStyleChoiceProvider,
          seekStyleChoiceSetting,
          BuiltinSeekStyle(SeekBarStyle.flat),
        ),
      ],
    );
    await settleIo(tester);
    expect(waveform.started, 0);
    expect(find.byType(KFlatStyledSeekBar), findsOneWidget);
    expect(find.byType(KWaveformSeekBar), findsNothing);
  });

  testWidgets(
    'switching to flat drops the levels, back to waveform restores them',
    (tester) async {
      final waveform = _CountingWaveform();
      final host = await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        overrides: [_fourMinutes, waveform.override],
      );
      await host.container
          .read(seekStyleChoiceProvider.notifier)
          .set(BuiltinSeekStyle(SeekBarStyle.flat));
      await settleIo(tester);
      await tester.pump();
      expect(find.byType(KWaveformSeekBar), findsNothing);
      expect(find.byType(KFlatStyledSeekBar), findsOneWidget);
      // Switching back to the waveform started it exactly when it was needed.
      final before = waveform.started;
      await host.container
          .read(seekStyleChoiceProvider.notifier)
          .set(BuiltinSeekStyle(SeekBarStyle.bars));
      await settleIo(tester);
      await tester.pump();
      expect(waveform.started, before + 1);
      expect(waveBar(tester).levels, isNotNull);
    },
  );

  for (final (name, options) in [
    ('squiggle drifting', const SquiggleSeekOptions()),
    ('squiggle still', const SquiggleSeekOptions(motion: SquiggleMotion.still)),
  ]) {
    testWidgets('$name never starts the waveform', (tester) async {
      final waveform = _CountingWaveform();
      await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        overrides: [
          _fourMinutes,
          waveform.override,
          _startsAt(
            seekStyleChoiceProvider,
            seekStyleChoiceSetting,
            BuiltinSeekStyle(SeekBarStyle.squiggle),
          ),
          _tuned('squiggle', options.toJson()),
        ],
      );
      await settleIo(tester);
      expect(waveform.started, 0);
    });
  }

  testWidgets('a flat style with a squiggle-music fallback never decodes', (
    tester,
  ) async {
    final waveform = _CountingWaveform();
    await pumpWithPlayer(
      tester,
      const Align(child: PlaybackWaveformSeekBar()),
      overrides: [
        _fourMinutes,
        waveform.override,
        _startsAt(
          seekStyleChoiceProvider,
          seekStyleChoiceSetting,
          BuiltinSeekStyle(SeekBarStyle.flat),
        ),
        _startsAt(
          seekFallbackChoiceProvider,
          seekFallbackChoiceSetting,
          BuiltinFallback(SeekBarFallback.squiggle),
        ),
        _tuned(
          'squiggle',
          const SquiggleSeekOptions(motion: SquiggleMotion.music).toJson(),
        ),
      ],
    );
    await settleIo(tester);
    expect(waveform.started, 0);
  });

  testWidgets('squiggle music as the fallback of a wave kind drifts and '
      'reads no levels', (tester) async {
    // The wave kind decodes for itself; the squiggle fallback adds nothing:
    // no waveform for the track, so it shows, and it must not follow music.
    final waveform = _CountingWaveform(status: WaveformStatus.none);
    await pumpWithPlayer(
      tester,
      const Align(child: PlaybackWaveformSeekBar()),
      overrides: [
        _fourMinutes,
        waveform.override,
        _startsAt(
          seekFallbackChoiceProvider,
          seekFallbackChoiceSetting,
          BuiltinFallback(SeekBarFallback.squiggle),
        ),
        _tuned(
          'squiggle',
          const SquiggleSeekOptions(motion: SquiggleMotion.music).toJson(),
        ),
      ],
    );
    await settleIo(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(waveform.started, 1, reason: 'only the wave kind decodes');
    expect(waveBar(tester).status, KWaveformStatus.none);
    expect(fallbackSquiggle(tester).look.motion, KSquiggleMotion.drift);
    expect(fallbackSquiggle(tester).level, isNull);
    expect(find.byType(KSeekGestureArea), findsOneWidget);
  });

  testWidgets('the flat ★ fallback uses the flat options', (tester) async {
    await pumpWithPlayer(
      tester,
      const Align(child: PlaybackWaveformSeekBar()),
      overrides: [
        _fourMinutes,
        _CountingWaveform(status: WaveformStatus.none).override,
        _tuned(
          'flat',
          const FlatSeekOptions(
            thickness: FlatThickness.thick,
            stroke: FlatStroke.dots,
            effect: FlatEffect.shine,
          ).toJson(),
        ),
      ],
    );
    await settleIo(tester);
    await tester.pump(const Duration(milliseconds: 300));
    final track = fallbackFlat(tester);
    expect(track.look.thickness, KFlatThickness.thick);
    expect(track.look.stroke, KFlatStroke.dots);
    expect(track.look.effect, KFlatEffect.shine);
  });

  testWidgets('a squiggle chosen with music motion follows the levels', (
    tester,
  ) async {
    final waveform = _CountingWaveform();
    await pumpWithPlayer(
      tester,
      const Align(child: PlaybackWaveformSeekBar()),
      overrides: [
        _fourMinutes,
        waveform.override,
        _startsAt(
          seekStyleChoiceProvider,
          seekStyleChoiceSetting,
          BuiltinSeekStyle(SeekBarStyle.squiggle),
        ),
        _tuned(
          'squiggle',
          const SquiggleSeekOptions(motion: SquiggleMotion.music).toJson(),
        ),
      ],
    );
    await settleIo(tester);
    await tester.pump(const Duration(milliseconds: 300));
    final bar = squiggleBar(tester);
    expect(bar.look.motion, KSquiggleMotion.music);
    expect(bar.levels, _levels);
    expect(find.byType(KWaveformSeekBar), findsNothing);
  });

  testWidgets(
    'a squiggle with music motion is never replaced by ★ when a track has no waveform',
    (tester) async {
      await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        overrides: [
          _fourMinutes,
          _CountingWaveform(status: WaveformStatus.none).override,
          _startsAt(
            seekStyleChoiceProvider,
            seekStyleChoiceSetting,
            BuiltinSeekStyle(SeekBarStyle.squiggle),
          ),
          _tuned(
            'squiggle',
            const SquiggleSeekOptions(motion: SquiggleMotion.music).toJson(),
          ),
        ],
      );
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 300));
      final bar = squiggleBar(tester);
      expect(bar.look.motion, KSquiggleMotion.music);
      expect(bar.levels, isNull);
      expect(find.byType(KFlatSeekTrack), findsNothing);
      expect(find.byType(KWaveformSeekBar), findsNothing);
    },
  );

  for (final style in [SeekBarStyle.flat, SeekBarStyle.squiggle]) {
    testWidgets('the playing state reaches the ${style.name} bar', (
      tester,
    ) async {
      final host = await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        overrides: [
          _fourMinutes,
          _startsAt(
            seekStyleChoiceProvider,
            seekStyleChoiceSetting,
            BuiltinSeekStyle(style),
          ),
        ],
      );
      await settleIo(tester);
      bool playing() => style == SeekBarStyle.flat
          ? flatBar(tester).playing
          : squiggleBar(tester).playing;
      expect(playing(), isTrue);
      await host.run(tester, host.h.c.pause);
      await settleIo(tester);
      expect(playing(), isFalse);
    });
  }

  for (final (name, fallback) in [
    ('squiggle', SeekBarFallback.squiggle),
    ('flat', SeekBarFallback.flat),
  ]) {
    testWidgets('the playing state reaches the $name ★ fallback track', (
      tester,
    ) async {
      final host = await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        overrides: [
          _fourMinutes,
          _CountingWaveform(status: WaveformStatus.none).override,
          _startsAt(
            seekFallbackChoiceProvider,
            seekFallbackChoiceSetting,
            BuiltinFallback(fallback),
          ),
        ],
      );
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 300));
      bool playing() => fallback == SeekBarFallback.squiggle
          ? fallbackSquiggle(tester).playing
          : fallbackFlat(tester).playing;
      expect(playing(), isTrue);
      await host.run(tester, host.h.c.pause);
      await settleIo(tester);
      expect(playing(), isFalse);
    });
  }

  group('custom colours', () {
    const custom = SeekPaint(
      mode: SeekPaintMode.gradient,
      a: SeekBoxCustom(0xFFE53935),
      b: SeekBoxCustom(0xFF3949AB),
    );

    KSeekColors expected(WidgetTester tester) {
      final scheme = Theme.of(tester.element(find.byType(Align).first))
          .colorScheme;
      return seekColoursOf(custom, scheme)!;
    }

    for (final style in SeekBarStyle.values) {
      testWidgets('a stored custom colour reaches the ${style.name} bar', (
        tester,
      ) async {
        await pumpWithPlayer(
          tester,
          const Align(child: PlaybackWaveformSeekBar()),
          overrides: [
            _fourMinutes,
            _startsAt(
              seekStyleChoiceProvider,
              seekStyleChoiceSetting,
              BuiltinSeekStyle(style),
            ),
            _startsAt(seekPaintProvider, seekPaintSetting, custom),
          ],
        );
        await settleIo(tester);
        final want = expected(tester);
        final got = switch (style) {
          SeekBarStyle.flat => flatBar(tester).look.colors,
          SeekBarStyle.squiggle => squiggleBar(tester).look.colors,
          SeekBarStyle.strands =>
            tester
                .widget<KStrandsSeekBar>(find.byType(KStrandsSeekBar))
                .look
                .colors,
          _ => waveBar(tester).look.colors,
        };
        expect(got, want);
        expect(got!.a, isNot(want.b));
        if (style != SeekBarStyle.flat &&
            style != SeekBarStyle.squiggle &&
            style != SeekBarStyle.strands) {
          expect(waveBar(tester).look.played, KWavePlayed.gradient);
        }
      });
    }

    for (final (name, fallback) in [
      ('squiggle', SeekBarFallback.squiggle),
      ('strands', SeekBarFallback.strands),
      ('flat', SeekBarFallback.flat),
    ]) {
      testWidgets('a stored custom colour reaches the $name ★ fallback track', (
        tester,
      ) async {
        await pumpWithPlayer(
          tester,
          const Align(child: PlaybackWaveformSeekBar()),
          overrides: [
            _fourMinutes,
            _CountingWaveform(status: WaveformStatus.none).override,
            _startsAt(
              seekFallbackChoiceProvider,
              seekFallbackChoiceSetting,
              BuiltinFallback(fallback),
            ),
            _startsAt(seekPaintProvider, seekPaintSetting, custom),
          ],
        );
        await settleIo(tester);
        await tester.pump(const Duration(milliseconds: 300));
        final colours = switch (fallback) {
          SeekBarFallback.squiggle =>
            tester
                .widget<KSquiggleTrack>(find.byType(KSquiggleTrack))
                .look
                .colors,
          SeekBarFallback.strands =>
            tester
                .widget<KStrandsTrack>(find.byType(KStrandsTrack))
                .look
                .colors,
          SeekBarFallback.flat =>
            tester
                .widget<KFlatSeekTrack>(find.byType(KFlatSeekTrack))
                .look
                .colors,
        };
        expect(colours, expected(tester));
      });
    }

    testWidgets('the default paint leaves the looks without colours', (
      tester,
    ) async {
      await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        overrides: [_fourMinutes],
      );
      await settleIo(tester);
      expect(waveBar(tester).look.colors, isNull);
    });
  });

  testWidgets('the ★ fallback keeps its own look, not the wave look', (
    tester,
  ) async {
    await pumpWithPlayer(
      tester,
      const Align(child: PlaybackWaveformSeekBar()),
      overrides: [
        _fourMinutes,
        _CountingWaveform(status: WaveformStatus.none).override,
        _tuned(
          'bars',
          const WaveSeekOptions(
            density: WaveDensity.dense,
            rest: WaveRest.outline,
          ).toJson(),
        ),
      ],
    );
    await settleIo(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(fallbackFlat(tester).look, const KFlatLook());
  });

  test('stored names decode, garbage falls back, reading writes nothing', () {
    expect(seekBarStyleSetting.defaultValue, SeekBarStyle.bars);
    expect(seekBarStyleSetting.decode('waveform'), SeekBarStyle.bars);
    expect(seekBarStyleSetting.decode('flat'), SeekBarStyle.flat);
    expect(seekBarStyleSetting.decode('bars'), SeekBarStyle.bars);
    for (final bad in <Object?>['sparkle', 3, null]) {
      expect(
        () => seekBarStyleSetting.decode(bad),
        throwsA(isA<FormatException>()),
      );
    }
    for (final s in SeekBarStyle.values) {
      expect(seekBarStyleSetting.decode(seekBarStyleSetting.encode(s)), s);
    }
    expect(seekBarFallbackSetting.defaultValue, SeekBarFallback.flat);
    expect(seekBarFallbackSetting.decode('squiggle'), SeekBarFallback.squiggle);
    expect(
      () => seekBarFallbackSetting.decode('bars'),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'needsWaveform: wave kinds and chosen squiggle/strands with music only',
    () {
      const drift = SquiggleSeekOptions();
      const music = SquiggleSeekOptions(motion: SquiggleMotion.music);
      const strandsMusic = StrandsSeekOptions();
      const strandsDrift = StrandsSeekOptions(motion: SquiggleMotion.drift);
      for (final s in [
        SeekBarStyle.bars,
        SeekBarStyle.dots,
        SeekBarStyle.line,
        SeekBarStyle.mirror,
      ]) {
        expect(needsWaveform(s, drift, strandsDrift), isTrue);
      }
      expect(needsWaveform(SeekBarStyle.flat, music, strandsMusic), isFalse);
      expect(
        needsWaveform(SeekBarStyle.squiggle, drift, strandsMusic),
        isFalse,
      );
      expect(needsWaveform(SeekBarStyle.squiggle, music, strandsDrift), isTrue);
      expect(needsWaveform(SeekBarStyle.strands, music, strandsDrift), isFalse);
      expect(needsWaveform(SeekBarStyle.strands, drift, strandsMusic), isTrue);
    },
  );

  testWidgets('a look that follows the music gets every report, another one '
      'only a moved head', (tester) async {
    for (final (motion, moved) in [
      (SquiggleMotion.music, true),
      (SquiggleMotion.drift, false),
    ]) {
      final reports = StreamController<PlaybackPosition>.broadcast();
      addTearDown(reports.close);
      await tester.pumpWidget(const SizedBox());
      await pumpWithPlayer(
        tester,
        const Align(child: PlaybackWaveformSeekBar()),
        play: false,
        overrides: [
          playbackPositionProvider.overrideWith((ref) => reports.stream),
          _CountingWaveform().override,
          _startsAt(
            seekStyleChoiceProvider,
            seekStyleChoiceSetting,
            BuiltinSeekStyle(SeekBarStyle.squiggle),
          ),
          _tuned('squiggle', SquiggleSeekOptions(motion: motion).toJson()),
        ],
      );
      await settleIo(tester);
      // 20 ms is far under a pixel of the 400 wide window on four minutes.
      for (final ms in [10000, 10020]) {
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
      expect(
        squiggleBar(tester).position,
        Duration(milliseconds: moved ? 10020 : 10000),
        reason: motion.name,
      );
    }
  });
}
