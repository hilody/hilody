import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/spectrum.dart';
import 'package:hilody/src/playback/state/equalizer_editor.dart';
import 'package:hilody/src/playback/state/equalizer_sync.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/spectrum_providers.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_curve.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_graph.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import '../../support/fake_audio_engine.dart';
import '../../support/ui_host.dart';

const phone = Size(400, 900);
const desktopSize = Size(1400, 900);

/// The equalizer page open over a player, with an engine that records what it
/// was given.
class EqualizerHost {
  EqualizerHost(this.ui, this.engine);

  final UiHost ui;
  final FakeAudioEngine engine;

  /// How many times the equalizer was stored since the page opened.
  int writes = 0;

  EqualizerState get saved => readSetting(ui.h.settings, equalizerSetting);
  List<EqualizerUserPreset> get presets =>
      readSetting(ui.h.settings, equalizerPresetsSetting);

  /// What the engine hears now.
  EqualizerState get heard => engine.equalizers.last;
}

/// Pumps an app with one button that opens the equalizer, and presses it.
Future<EqualizerHost> openEqualizer(
  WidgetTester tester, {
  EqualizerState? state,
  List<EqualizerUserPreset> presets = const [],
  Size size = phone,
  double textScale = 1,
  bool play = true,
  List<Override> overrides = const [],
  Spectrum? spectrum,
  Override? spectrumOverride,
}) async {
  final engine = FakeAudioEngine();
  final ui = await pumpWithPlayer(
    tester,
    Builder(
      builder: (context) => TextButton(
        onPressed: () => showEqualizer(context),
        child: const Text('open'),
      ),
    ),
    size: size,
    textScale: textScale,
    play: play,
    overrides: [
      // No native decode in a widget test.
      spectrumOverride ?? spectrumProvider.overrideWith((ref) => spectrum),
      equalizerSyncProvider.overrideWith((ref) {
        final sync = EqualizerSync(settings: ref.read(settingsStoreProvider))
          ..attach(engine);
        ref.onDispose(sync.dispose);
        return sync;
      }),
      ...overrides,
    ],
  );
  await ui.run(tester, () async {
    await writeSetting(ui.h.settings, equalizerPresetsSetting, presets);
    await writeSetting(
      ui.h.settings,
      equalizerSetting,
      state ?? EqualizerState(enabled: true),
    );
  });
  final host = EqualizerHost(ui, engine);
  final sub = ui.h.settings.changes
      .where((k) => k == equalizerSetting.key)
      .listen((_) => host.writes++);
  addTearDown(sub.cancel);
  await tester.tap(find.text('open'));
  await settle(tester);
  return host;
}

/// Lets routes, stored changes and database reads finish.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await settleIo(tester);
  await tester.pump(const Duration(milliseconds: 500));
}

/// The finger stays where it is until its drag is heard.
Future<void> rest(WidgetTester tester) =>
    tester.pump(EqualizerEditor.restTime);

final _graph = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is EqualizerGraphPainter,
);

EqualizerGraphPainter painterOf(WidgetTester tester) =>
    tester.widget<CustomPaint>(_graph).painter! as EqualizerGraphPainter;

/// Where the dot of [band] is on screen.
Offset dotOf(WidgetTester tester, int band) {
  final rect = tester.getRect(_graph);
  return rect.topLeft +
      Offset(
        equalizerBandX(band, rect.width),
        equalizerDbToY(painterOf(tester).gains[band], rect.height),
      );
}

/// Pixels of a phone graph per dB.
const phonePixelsPerDb = 88 / 12;

/// Puts a finger on [at] and drags it up by [up] pixels past the touch slop,
/// without lifting.
Future<TestGesture> dragUp(
  WidgetTester tester,
  Offset at,
  double up, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final gesture = await tester.startGesture(at, kind: kind);
  await tester.pump();
  final slop = kind == PointerDeviceKind.mouse
      ? kPrecisePointerPanSlop
      : kTouchSlop;
  await gesture.moveBy(Offset(0, -up.sign * slop));
  await gesture.moveBy(Offset(0, -up));
  await tester.pump();
  return gesture;
}

/// Puts a finger on the knob at [at] and drags it right by [right] pixels past
/// the touch slop, without lifting.
Future<TestGesture> turnKnob(
  WidgetTester tester,
  Offset at,
  double right,
) async {
  final gesture = await tester.startGesture(at);
  await tester.pump();
  await gesture.moveBy(Offset(right.sign * kTouchSlop, 0));
  await gesture.moveBy(Offset(right, 0));
  await tester.pump();
  return gesture;
}

/// Taps [finder] once it is in view.
Future<void> tapShown(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await settle(tester);
}
