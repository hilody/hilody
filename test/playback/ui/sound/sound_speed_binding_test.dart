import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/setting.dart' show writeSetting;
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/state/playback_settings_providers.dart';
import 'package:hilody/src/playback/state/player_controller.dart';
import 'package:hilody/src/playback/ui/sound/sound_speed_binding.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../support/memory_settings_store.dart';
import 'sound_test_host.dart';

/// A controller whose speed command always fails.
class _FailingController extends Fake implements PlayerController {
  int calls = 0;

  @override
  Future<void> setSpeed(double speed, {int? forEntry}) async {
    calls++;
    throw StateError('engine gone');
  }
}

/// A controller whose speed command ends when the test says, and whose
/// setting reaches the store 5 ms after that: the setting arrives after the
/// command is over, the way the real one's does (it does not await the write).
class _LateSettingController extends Fake implements PlayerController {
  _LateSettingController(this.store);

  final MemorySettingsStore store;
  final gate = Completer<void>();

  @override
  Future<void> setSpeed(double speed, {int? forEntry}) async {
    await gate.future;
    Timer(
      const Duration(milliseconds: 5),
      () => writeSetting(store, speedSetting, speed),
    );
  }
}

void main() {
  testWidgets('a setting that arrives late never shows the old speed between', (
    tester,
  ) async {
    final store = MemorySettingsStore();
    final controller = _LateSettingController(store);
    await pumpPlain(
      tester,
      ProviderScope(
        overrides: [
          playerControllerProvider.overrideWithValue(controller),
          settingsStoreProvider.overrideWithValue(store),
        ],
        child: const SoundSpeedBinding(),
      ),
    );
    await tester.tap(find.widgetWithText(KChip, '1.50'));
    // Frames pass while the command runs: the page keeps the wanted speed.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(sliderOf(tester).value, 1.5, reason: 'command under way');
    controller.gate.complete();
    // The frame right after the command ends: the setting is not there yet
    // (a wanted speed dropped at once would show the old 1 here).
    await tester.pump();
    expect(sliderOf(tester).value, 1.5, reason: 'frame after the command');
    // The setting arrives before the next frame: no flash of the old one.
    await tester.pump(const Duration(milliseconds: 10));
    expect(sliderOf(tester).value, 1.5, reason: 'setting arrived');
    await tester.pump();
    expect(store.read(speedSetting.key), 1.5);
  });

  testWidgets(
    'once no command is left the setting wins over the wanted speed',
    (tester) async {
      final host = await pumpSound(tester, const SoundSpeedBinding());
      final gate = (await tester.runAsync(() async => Completer<void>()))!;
      host.h.engine.speedGate = gate.future;
      await tester.runAsync(
        () => tester.tap(find.widgetWithText(KChip, '1.50')),
      );
      await tester.pump();
      expect(sliderOf(tester).value, 1.5, reason: 'wanted while it is busy');
      // Something else (a media client) sets another speed meanwhile.
      await tester.runAsync(
        () async => host.container.read(speedProvider.notifier).set(0.8),
      );
      await tester.pump();
      expect(sliderOf(tester).value, 1.5, reason: 'still busy: the wanted one');
      await host.run(tester, () async => gate.complete());
      await tester.pump();
      await tester.pump();
      expect(sliderOf(tester).value, 0.8, reason: 'never stuck on the wanted');
    },
  );

  testWidgets('a failed speed command is logged, not thrown, and the number '
      'goes back to the setting', (tester) async {
    final failing = _FailingController();
    await pumpPlain(
      tester,
      ProviderScope(
        overrides: [
          playerControllerProvider.overrideWithValue(failing),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        ],
        child: const SoundSpeedBinding(),
      ),
    );
    await tester.tap(find.widgetWithText(KChip, '1.50'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(failing.calls, 1);
    expect(tester.takeException(), isNull);
    expect(sliderOf(tester).value, 1, reason: 'the setting is still 1x');
  });

  testWidgets('keys held down in one frame send absolute speeds in order', (
    tester,
  ) async {
    final host = await pumpSound(tester, const SoundSpeedBinding());
    final base = host.h.engine.speeds.length;
    final box = tester.getRect(find.byType(KSlider));
    await tester.tapAt(Offset(box.left + box.width / 3, box.center.dy));
    await tester.pump();
    await host.run(tester, () async {
      await simulateKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await simulateKeyDownEvent(LogicalKeyboardKey.arrowRight);
    });
    await simulateKeyUpEvent(LogicalKeyboardKey.arrowRight);
    final sent = host.h.engine.speeds.sublist(base);
    expect(sent.last, closeTo(1.1, 1e-9));
    expect(sliderOf(tester).value, closeTo(1.1, 1e-9));
  });
}
