import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/spectrum.dart';
import 'package:hilody/src/playback/state/spectrum_providers.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_compare_button.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_graph.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_spectrum_bars.dart';
import 'package:material_ui/material_ui.dart';

import 'equalizer_test_host.dart';

const _frameTime = Duration(milliseconds: 16);

/// Three seconds, every band at the level [byte] gives for its frame.
Spectrum _spectrum(int Function(int frame) byte) {
  final bands = Uint8List(90 * spectrumBandCount);
  for (var f = 0; f < 90; f++) {
    bands.fillRange(
      f * spectrumBandCount,
      (f + 1) * spectrumBandCount,
      byte(f),
    );
  }
  return Spectrum(bands, 3000);
}

/// About -24 dBFS all the way.
final _steady = _spectrum((_) => 191);

final _bars = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is EqualizerSpectrumPainter,
);

Float32List _heights(WidgetTester tester) =>
    (tester.widget<CustomPaint>(_bars).painter! as EqualizerSpectrumPainter)
        .heights;

/// Pumps [count] frames; no `pumpAndSettle` while the ticker runs.
Future<void> _frames(
  WidgetTester tester,
  int count, [
  Duration step = _frameTime,
]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(step);
  }
}

/// Pauses the player.
Future<void> _pause(WidgetTester tester, EqualizerHost host) =>
    host.ui.run(tester, host.ui.h.c.pause);

void main() {
  testWidgets('playing draws the bars, pausing lets them fall and stop', (
    tester,
  ) async {
    final host = await openEqualizer(tester, spectrum: _steady);
    await _frames(tester, 3);
    expect(_heights(tester)[0], greaterThan(0.3));
    expect(tester.binding.hasScheduledFrame, isTrue);

    await _pause(tester, host);
    final falling = _heights(tester)[0];
    await _frames(tester, 1);
    expect(_heights(tester)[0], inExclusiveRange(0, falling));
    await _frames(tester, 120);
    expect(_heights(tester), everyElement(0));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('bars fall the same at 60 and 120 Hz', (tester) async {
    final host = await openEqualizer(tester, spectrum: _steady);
    await _frames(tester, 3);
    await _pause(tester, host);
    await tester.pump(Duration.zero);
    final from = _heights(tester)[0];
    await _frames(tester, 6, const Duration(microseconds: 16666));
    final slow = _heights(tester)[0] / from;

    await host.ui.run(tester, host.ui.h.c.play);
    await _frames(tester, 3);
    await _pause(tester, host);
    await tester.pump(Duration.zero);
    final again = _heights(tester)[0];
    await _frames(tester, 12, const Duration(microseconds: 8333));
    expect(_heights(tester)[0] / again, closeTo(slow, 0.01));
  });

  testWidgets('between two reports the clock runs at the playback speed', (
    tester,
  ) async {
    // Silent until second 0.5 of the track, loud after it.
    final host = await openEqualizer(
      tester,
      spectrum: _spectrum((f) => f < 15 ? 0 : 230),
    );
    await host.ui.run(tester, () => host.ui.h.c.setSpeed(2));
    // The file is open and reports where it is.
    host.ui.h.engine.emit(
      EngineLoaded(host.ui.h.loadedToken, const Duration(seconds: 3)),
    );
    await host.ui.run(tester, () async {});
    host.ui.h.engine.tickPosition(const Duration(milliseconds: 1));
    await host.ui.run(tester, () async {});
    await _frames(tester, 2);
    expect(_heights(tester)[0], lessThan(0.05));
    // 0.3 s of wall time is 0.6 s of the track.
    await _frames(tester, 3, const Duration(milliseconds: 100));
    expect(_heights(tester)[0], greaterThan(0.3));

    // A seek back is followed at once (the bars then fall to it).
    host.ui.h.engine.tickPosition(const Duration(milliseconds: 1500));
    await host.ui.run(tester, () async {});
    await _frames(tester, 2);
    await host.ui.run(
      tester,
      () => host.ui.h.c.seek(const Duration(milliseconds: 100)),
    );
    // The engine reports where it landed.
    host.ui.h.engine.tickPosition(const Duration(milliseconds: 100));
    await host.ui.run(tester, () async {});
    final before = _heights(tester)[0];
    await _frames(tester, 2);
    expect(_heights(tester)[0], lessThan(before));
  });

  testWidgets('reduced motion reads no spectrum and draws nothing', (
    tester,
  ) async {
    var reads = 0;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await openEqualizer(
      tester,
      spectrumOverride: spectrumProvider.overrideWith((ref) {
        reads++;
        return _steady;
      }),
    );
    expect(find.byType(EqualizerGraph), findsOneWidget);
    expect(reads, 0);
    expect(_bars, findsNothing);
  });

  testWidgets('without a spectrum there are no bars and no ticker', (
    tester,
  ) async {
    await openEqualizer(tester);
    await _frames(tester, 3);
    expect(_bars, findsNothing);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('moving bars repaint only themselves', (tester) async {
    await openEqualizer(
      tester,
      spectrum: _spectrum((f) => f.isEven ? 120 : 220),
    );
    await _frames(tester, 3);
    var bars = 0, curve = 0, text = 0;
    final built = <Type>[];
    debugOnProfilePaint = (object) {
      // The labels share the card's layer: none may be painted again.
      if (object is RenderParagraph) text++;
      if (object is! RenderCustomPaint) return;
      if (object.painter is EqualizerSpectrumPainter) bars++;
      if (object.painter is EqualizerGraphPainter) curve++;
    };
    debugOnRebuildDirtyWidget = (element, _) =>
        built.add(element.widget.runtimeType);
    try {
      await _frames(tester, 10);
    } finally {
      debugOnProfilePaint = null;
      debugOnRebuildDirtyWidget = null;
    }
    expect(bars, 10);
    expect(curve, 0);
    expect(text, 0);
    // The curve has a layer of its own too.
    final line = tester.renderObject(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is EqualizerGraphPainter,
      ),
    );
    expect(line.parent, isA<RenderRepaintBoundary>());
    expect(built, isEmpty);
  });

  testWidgets('a band pulled down moves its bars in the next frame', (
    tester,
  ) async {
    await openEqualizer(tester, spectrum: _steady);
    await _frames(tester, 3);
    // Band 13 is the centre of the 500 Hz equalizer band.
    final before = _heights(tester)[13];
    final far = _heights(tester)[28];
    final gesture = await dragUp(
      tester,
      dotOf(tester, 4),
      -6 * phonePixelsPerDb,
    );
    expect(_heights(tester)[13], closeTo(before - 6 / 48, 0.02));
    expect(_heights(tester)[28], closeTo(far, 0.01));
    await gesture.cancel();
    await _frames(tester, 1);
  });

  testWidgets('a silent band stays flat when it is raised', (tester) async {
    await openEqualizer(tester, spectrum: _spectrum((_) => 0));
    await _frames(tester, 3);
    final flat = _heights(tester)[13];
    final gesture = await dragUp(
      tester,
      dotOf(tester, 4),
      12 * phonePixelsPerDb,
    );
    expect(_heights(tester)[13], flat);
    await gesture.cancel();
    await _frames(tester, 1);
  });

  testWidgets('off: the bars have no colour', (tester) async {
    List<Color> colors() =>
        (tester.widget<CustomPaint>(_bars).painter! as EqualizerSpectrumPainter)
            .colors;
    final host = await openEqualizer(
      tester,
      state: EqualizerState(),
      spectrum: _steady,
    );
    expect(colors().toSet(), hasLength(1));
    await host.ui.run(
      tester,
      () => writeSetting(
        host.ui.h.settings,
        equalizerSetting,
        EqualizerState(enabled: true),
      ),
    );
    await _frames(tester, 1);
    expect(colors().toSet(), hasLength(3));
  });

  testWidgets('the curve adds nothing while off or hearing the original', (
    tester,
  ) async {
    final boost = EqualizerPreset.bass.gains;
    final host = await openEqualizer(
      tester,
      state: EqualizerState(gains: boost),
      spectrum: _steady,
    );
    await _frames(tester, 3);
    final plain = spectrumBarHeight(_steady.levelsAt(Duration.zero)[4], 0, 4);
    expect(_heights(tester)[4], closeTo(plain, 1e-6));

    await host.ui.run(
      tester,
      () => writeSetting(
        host.ui.h.settings,
        equalizerSetting,
        EqualizerState(enabled: true, gains: boost),
      ),
    );
    await _frames(tester, 1);
    expect(_heights(tester)[4], greaterThan(plain + 0.08));

    await tester.ensureVisible(find.byType(EqualizerCompareButton));
    await tester.pump();
    final hold = await tester.startGesture(
      tester.getCenter(find.byType(EqualizerCompareButton)),
    );
    await _frames(tester, 40);
    expect(_heights(tester)[4], closeTo(plain, 1e-3));
    await hold.up();
    await _frames(tester, 1);
  });

  testWidgets('a stalled file is not run on for more than a second', (
    tester,
  ) async {
    // Loud for two seconds, then silent.
    await openEqualizer(tester, spectrum: _spectrum((f) => f < 60 ? 230 : 0));
    await _frames(tester, 40, const Duration(milliseconds: 100));
    expect(_heights(tester)[0], greaterThan(0.3));
  });
}
