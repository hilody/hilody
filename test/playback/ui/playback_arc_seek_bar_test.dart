import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/domain/waveform.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../plugins/fixtures/image_bytes.dart';
import '../../support/async_settle.dart';
import '../support/fake_skin_codec.dart';
import '../support/seek_style_fixtures.dart' show FakeInstalledSeekStyles;
import '../support/ui_host.dart';

final _flatId = 'skin-${'1'.padLeft(32, '0')}';

final _flatSkin = InstalledSkinSeekStyle(
  installId: _flatId,
  name: 'Flat',
  version: 1,
  sha256: 'sha',
  revision: 1,
  spec: const SeekbarSpec(track: FlatTrack(), primary: SkinRgbColor(0x22CC88)),
);

final _followingId = 'skin-${'2'.padLeft(32, '0')}';

final _followingSkin = InstalledSkinSeekStyle(
  installId: _followingId,
  name: 'Following',
  version: 1,
  sha256: 'sha-2',
  revision: 1,
  readAsset: (_) async => pngBytes(16, 16),
  spec: const SeekbarSpec(
    track: FlatTrack(),
    thumb: SpriteThumb(
      image: 'assets/flat.png',
      width: 16,
      height: 16,
      anchorX: 0.5,
      anchorY: 0.5,
      pulse: 0.3,
    ),
  ),
);

void main() {
  late UiHost host;

  Future<KArcSeekBar> pump(
    WidgetTester tester, {
    required SeekStyleChoice main,
    SeekFallbackChoice? fallback,
    PlaybackPosition playback = const PlaybackPosition(
      entryId: 1,
      position: Duration(seconds: 10),
      duration: Duration(minutes: 4),
    ),
    List<Override> overrides = const [],
  }) async {
    host = await pumpWithPlayer(
      tester,
      Align(child: PlaybackWaveformSeekBar(arc: ArcGeometry(width: 360))),
      seekStyles: FakeInstalledSeekStyles([_flatSkin, _followingSkin]),
      overrides: [
        playbackPositionProvider.overrideWith((ref) => Stream.value(playback)),
        seekSkinLoaderProvider.overrideWithValue(FakeCodecFactory().loader()),
        ...overrides,
      ],
    );
    await host.container.read(seekStyleChoiceProvider.notifier).set(main);
    if (fallback != null) {
      await host.container
          .read(seekFallbackChoiceProvider.notifier)
          .set(fallback);
    }
    await settleIo(tester);
    expect(find.byType(KWaveformSeekBar), findsNothing);
    expect(find.byType(KSquiggleSeekBar), findsNothing);
    expect(find.byType(KFlatStyledSeekBar), findsNothing);
    return tester.widget(find.byType(KArcSeekBar));
  }

  const bars = BuiltinSeekStyle(SeekBarStyle.bars);

  testWidgets('after a release the start time is the target', (tester) async {
    final bar = await pump(
      tester,
      main: const BuiltinSeekStyle(SeekBarStyle.flat),
    );
    await host.run(
      tester,
      () async => bar.onSeek(const Duration(seconds: 100)),
    );
    // The player still publishes the old position.
    expect(
      tester.widget<KArcSeekBar>(find.byType(KArcSeekBar)).position,
      const Duration(seconds: 100),
    );
  });

  for (final (published, known) in [
    // Not open yet, the player already says the length.
    (const Duration(minutes: 4), const Duration(minutes: 4)),
    // Not even that: the track's own.
    (null, null),
  ]) {
    testWidgets('while a file opens it shows the length, not seekable '
        '(published $published)', (tester) async {
      final bar = await pump(
        tester,
        main: const BuiltinSeekStyle(SeekBarStyle.flat),
        playback: PlaybackPosition(
          entryId: 1,
          position: Duration.zero,
          duration: published,
          seekable: false,
        ),
      );
      expect(bar.duration, isNull);
      await host.run(
        tester,
        () => host.h.db.customUpdate(
          'UPDATE tracks SET duration_ms = 200000',
          updates: {host.h.db.tracks},
        ),
      );
      await settleIo(tester);
      expect(
        tester.widget<KArcSeekBar>(find.byType(KArcSeekBar)).length,
        known ?? const Duration(seconds: 200),
      );
    });
  }

  testWidgets('a flat skin is bent', (tester) async {
    final bar = await pump(tester, main: SkinSeekStyle(_flatId));
    expect(bar.skin, isNotNull);
    expect(bar.duration, const Duration(minutes: 4));
  });

  testWidgets('a style that cannot bend gives way to a flat favourite', (
    tester,
  ) async {
    final bar = await pump(tester, main: bars, fallback: SkinFallback(_flatId));
    expect(bar.skin, isNotNull);
  });

  testWidgets('else to the built-in flat bar', (tester) async {
    final bar = await pump(
      tester,
      main: bars,
      fallback: const BuiltinFallback(SeekBarFallback.squiggle),
    );
    expect(bar.skin, isNull);
    expect(bar.look.thickness, KFlatThickness.mid);
  });

  testWidgets('a following skin reads the waveform as the main style, never as '
      'the favourite', (tester) async {
    for (final (main, fallback, reads) in [
      (bars, SkinFallback(_followingId), false),
      (SkinSeekStyle(_followingId), null, true),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pump(tester, main: main, fallback: fallback);
      await pumpUntil(
        tester,
        () =>
            tester
                .widget<KArcSeekBar>(find.byType(KArcSeekBar))
                .skin
                ?.skin
                .thumb !=
            null,
        what: 'the thumb of the following skin',
      );
      // ignore: deprecated_member_use -- riverpod 3.5 has no `.exist` yet
      expect(host.container.exists(waveformProvider), reads, reason: '$main');
    }
  });

  testWidgets('a following main skin gets the levels of the song', (
    tester,
  ) async {
    final levels = Uint8List.fromList(List.generate(120, (i) => i));
    await pump(
      tester,
      main: SkinSeekStyle(_followingId),
      overrides: [
        waveformProvider.overrideWith((ref) async* {
          final now = await ref.watch(nowPlayingProvider.future);
          yield WaveformView(
            entryId: now.entryId,
            levels: levels,
            durationMs: 240000,
            status: WaveformStatus.ready,
          );
        }),
      ],
    );
    await pumpUntil(
      tester,
      () =>
          tester.widget<KArcSeekBar>(find.byType(KArcSeekBar)).levels != null,
      what: 'the levels on the bent bar',
    );
    expect(
      tester.widget<KArcSeekBar>(find.byType(KArcSeekBar)).levels,
      levels,
    );
  });
}
