import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/state/system_audio_provider.dart';
import 'package:hilody/src/playback/ui/sound/sound_volume_section.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import 'sound_test_host.dart';

void main() {
  const section = SoundVolumeSection();

  testWidgets(
    'app volume at 60 %: slider 0-100, percent text, no system line',
    (tester) async {
      final host = await pumpSound(tester, section);
      await host.run(tester, () => host.h.c.setVolume(60));
      expect(find.text('Volume'), findsOneWidget);
      expect(find.text('60 %'), findsOneWidget);
      final slider = sliderOf(tester);
      expect([slider.value, slider.min, slider.max], [60, 0, 100]);
      expect(slider.drag, KSliderDrag.exclusive);
      expect(find.textContaining('System volume'), findsNothing);
      expect(find.byIcon(KIcons.volume), findsOneWidget);
    },
  );

  testWidgets('a low level shows the one-wave icon, muted shows 0 % and off', (
    tester,
  ) async {
    final host = await pumpSound(tester, section);
    await host.run(tester, () => host.h.c.setVolume(30));
    expect(find.byIcon(KIcons.volumeLow), findsOneWidget);
    await host.tap(tester, byIconButton('Mute'));
    expect(find.text('0 %'), findsOneWidget);
    expect(find.byIcon(KIcons.volumeOff), findsOneWidget);
    expect(byIconButton('Unmute'), findsOneWidget);
    expect(sliderOf(tester).stepFrom, 30, reason: 'continues from before');
    await host.tap(tester, byIconButton('Unmute'));
    expect(find.text('30 %'), findsOneWidget);
  });

  testWidgets('dragging the slider changes the volume while it moves', (
    tester,
  ) async {
    final host = await pumpSound(tester, section);
    await host.run(tester, () => host.h.c.setVolume(10));
    final box = tester.getRect(find.byType(KSlider));
    await tester.runAsync(() async {
      final g = await tester.startGesture(
        Offset(box.left + box.width * 0.2, box.center.dy),
      );
      await g.moveTo(Offset(box.left + box.width * 0.8, box.center.dy));
      await host.h.settle();
      await g.up();
      await host.h.settle();
    });
    await tester.pump();
    expect(sliderOf(tester).value, inInclusiveRange(70, 90));
  });

  testWidgets('own volume on Android: system line, mute stays the app level', (
    tester,
  ) async {
    final audio = RecordingSystemAudio(index: 9, max: 15);
    final host = await pumpSound(
      tester,
      section,
      overrides: [systemAudioProvider.overrideWithValue(audio)],
    );
    await host.run(tester, () async {});
    // System mode first: no line, the slider counts the phone's steps.
    expect(find.textContaining('System volume'), findsNothing);
    expect(sliderOf(tester).divisions, 15);
    await host.run(tester, () => host.h.c.setOwnVolume(true));
    await host.run(tester, () => host.h.c.setVolume(72));
    expect(find.text('System volume 60 %'), findsOneWidget);
    expect(find.text('72 %'), findsOneWidget);
    expect([sliderOf(tester).min, sliderOf(tester).max], [0, 100]);
    await host.tap(tester, find.text('System volume 60 %'));
    expect(audio.panelCalls, 1);
    final line = tester.getRect(
      find.ancestor(
        of: find.text('System volume 60 %'),
        matching: find.byType(InkWell),
      ),
    );
    expect(line.height, 40);
    expect(line.width, 412, reason: 'the tint spans the full width');
    await host.tap(tester, byIconButton('Mute'));
    expect(find.text('0 %'), findsOneWidget);
    expect(audio.calls, isNot(contains('mute')), reason: 'the app level');
  });

  testWidgets('the system line shows a focus ring', (tester) async {
    final audio = RecordingSystemAudio(index: 9, max: 15);
    final host = await pumpSound(
      tester,
      section,
      overrides: [systemAudioProvider.overrideWithValue(audio)],
    );
    await host.run(tester, () => host.h.c.setOwnVolume(true));
    await host.run(tester, () => host.h.c.setVolume(72));
    final line = find.text('System volume 60 %');
    final ring = find.ancestor(of: line, matching: find.byType(KFocusRing));
    var focused = false;
    for (var i = 0; i < 12 && !focused; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      focused =
          ring.evaluate().isNotEmpty &&
          tester.widget<KFocusRing>(ring.first).focused;
    }
    expect(focused, isTrue);
  });

  testWidgets('a fixed-volume output dims the slider and the mute button', (
    tester,
  ) async {
    final host = await pumpSound(
      tester,
      section,
      overrides: [
        systemAudioProvider.overrideWithValue(
          RecordingSystemAudio(fixed: true),
        ),
      ],
    );
    await host.run(tester, () async {});
    expect(sliderOf(tester).onChanged, isNull);
    expect(
      tester.widget<KIconButton>(find.byType(KIconButton)).onPressed,
      isNull,
    );
  });

  testWidgets('the system volume follows a hardware key', (tester) async {
    final audio = RecordingSystemAudio(index: 9, max: 15);
    final host = await pumpSound(
      tester,
      section,
      overrides: [systemAudioProvider.overrideWithValue(audio)],
    );
    await host.run(tester, () async {});
    expect(find.text('60 %'), findsOneWidget);
    await host.run(tester, () async => audio.external(index: 12));
    expect(find.text('80 %'), findsOneWidget);
  });

  testWidgets('360 wide at 200 % text: no overflow, percent keeps its room', (
    tester,
  ) async {
    final audio = RecordingSystemAudio(index: 15, max: 15);
    final host = await pumpSound(
      tester,
      section,
      size: const Size(360, 640),
      textScale: 2,
      overrides: [systemAudioProvider.overrideWithValue(audio)],
    );
    await host.run(tester, () => host.h.c.setOwnVolume(true));
    await host.run(tester, () => host.h.c.setVolume(100));
    expect(tester.takeException(), isNull);
    expect(find.text('100 %'), findsOneWidget);
    expect(find.textContaining('System volume'), findsOneWidget);
  });

  for (final (width, scale) in [(393.0, 1.0), (412.0, 1.0), (360.0, 2.0)]) {
    testWidgets('the system line is centred in the sheet at $width, ×$scale', (
      tester,
    ) async {
      final audio = RecordingSystemAudio(index: 9, max: 15);
      final host = await pumpSound(
        tester,
        section,
        size: Size(width, 900),
        textScale: scale,
        overrides: [systemAudioProvider.overrideWithValue(audio)],
      );
      await host.run(tester, () => host.h.c.setOwnVolume(true));
      await host.run(tester, () => host.h.c.setVolume(72));
      final text = tester.getRect(find.text('System volume 60 %'));
      final line = find.ancestor(
        of: find.text('System volume 60 %'),
        matching: find.byType(InkWell),
      );
      final icon = tester.getRect(find.byIcon(KIcons.openInNew));
      expect(
        (text.left + icon.right) / 2,
        closeTo(width / 2, 1),
        reason: 'text and icon as one group',
      );
      expect(tester.getRect(line).width, width, reason: 'full-width tap area');
    });
  }

  testWidgets('Vietnamese words', (tester) async {
    await pumpSound(tester, section, locale: 'vi');
    expect(find.text('Âm lượng'), findsOneWidget);
  });

  testWidgets('the system line and the percent text use one formula (min 1)', (
    tester,
  ) async {
    final audio = RecordingSystemAudio(index: 8, min: 1, max: 15);
    final host = await pumpSound(
      tester,
      section,
      overrides: [systemAudioProvider.overrideWithValue(audio)],
    );
    await host.run(tester, () async {});
    final shown = find.textContaining(RegExp(r'^\d+ %$'));
    final text = tester.widget<Text>(shown).data!;
    await host.run(tester, () => host.h.c.setOwnVolume(true));
    await host.run(tester, () => host.h.c.setVolume(50));
    expect(find.text('System volume $text'), findsOneWidget);
  });
}
