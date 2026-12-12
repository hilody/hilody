import 'dart:ui' show Size;

import 'package:flutter/gestures.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/state/system_audio_provider.dart';
import 'package:kanaru/src/playback/state/volume_controls_view.dart';
import 'package:kanaru/src/playback/ui/volume_control.dart';
import 'package:kanaru/src/playback/ui/volume_icon.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../support/fake_system_audio.dart';
import '../../support/icon_button_finders.dart';
import '../support/ui_host.dart';

VolumeView _app(int volume) =>
    VolumeView.app(volume: volume, before: null, wanted: null);

void main() {
  group('volumeIconFor', () {
    test('off when muted or at 0, one wave under half, full from half', () {
      expect(volumeIconFor(_app(0)), KIcons.volumeOff);
      expect(volumeIconFor(_app(1)), KIcons.volumeLow);
      expect(volumeIconFor(_app(49)), KIcons.volumeLow);
      expect(volumeIconFor(_app(50)), KIcons.volume);
      expect(volumeIconFor(_app(100)), KIcons.volume);
    });

    test('an unknown level shows the plain speaker, never a mute', () {
      expect(volumeIconFor(const VolumeView.unknown()), KIcons.volume);
    });

    test('the system level counts as a share of its own range', () {
      VolumeView system(int index, {bool muted = false}) => VolumeView.system(
        state: FakeSystemAudio(index: index, muted: muted, max: 15).current,
        wanted: null,
        levelBeforeMute: null,
      );
      expect(volumeIconFor(system(7)), KIcons.volumeLow, reason: '47 %');
      expect(volumeIconFor(system(8)), KIcons.volume, reason: '53 %');
      expect(volumeIconFor(system(8, muted: true)), KIcons.volumeOff);
    });
  });

  testWidgets('app mode: the icon follows the level and the slider is 0-100', (
    tester,
  ) async {
    final host = await pumpWithPlayer(
      tester,
      const VolumeControl(),
      size: const Size(800, 200),
    );
    await host.run(tester, () => host.h.c.setVolume(30));
    expect(find.byIcon(KIcons.volumeLow), findsOneWidget);
    var slider = tester.widget<KSlider>(find.byType(KSlider));
    expect([slider.value, slider.min, slider.max], [30, 0, 100]);
    expect(slider.divisions, isNull);
    expect(slider.keyStep, 5);
    expect(slider.valueToText!(30), '30%');
    await host.run(tester, () => host.h.c.setVolume(80));
    expect(find.byIcon(KIcons.volume), findsOneWidget);
    await host.tap(tester, byIconButton('Mute'));
    expect(find.byIcon(KIcons.volumeOff), findsOneWidget);
    slider = tester.widget<KSlider>(find.byType(KSlider));
    expect(slider.stepFrom, 80);
  });

  testWidgets('system mode: the phone level, mute and wheel go to the system', (
    tester,
  ) async {
    final audio = FakeSystemAudio(index: 8, max: 15);
    final host = await pumpWithPlayer(
      tester,
      const VolumeControl(),
      size: const Size(800, 200),
      overrides: [systemAudioProvider.overrideWithValue(audio)],
    );
    await host.run(tester, () async {});
    final slider = tester.widget<KSlider>(find.byType(KSlider));
    expect([slider.value, slider.max, slider.divisions], [8, 15, 15]);
    expect(find.byIcon(KIcons.volume), findsOneWidget);
    expect(slider.keyStep, 1);
    expect(slider.valueToText!(8), '53%', reason: 'a share of the range');

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.runAsync(() async {
      await tester.sendEventToBinding(
        pointer.hover(tester.getCenter(find.byType(VolumeControl))),
      );
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -20)));
      await host.h.settle();
    });
    await tester.pump();
    expect(audio.calls, ['set:9'], reason: 'one notch, one step');

    await host.tap(tester, byIconButton('Mute'));
    expect(audio.calls, ['set:9', 'mute']);
    expect(find.byIcon(KIcons.volumeOff), findsOneWidget);
    expect(byIconButton('Unmute'), findsOneWidget);
  });

  testWidgets('a fixed-volume output locks the button and the slider', (
    tester,
  ) async {
    final audio = FakeSystemAudio(fixed: true);
    final host = await pumpWithPlayer(
      tester,
      const VolumeControl(),
      size: const Size(800, 200),
      overrides: [systemAudioProvider.overrideWithValue(audio)],
    );
    await host.run(tester, () async {});
    expect(tester.widget<KSlider>(find.byType(KSlider)).onChanged, isNull);
    expect(
      tester.widget<KIconButton>(find.byType(KIconButton)).onPressed,
      isNull,
    );
  });
}
