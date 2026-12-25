import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/system_audio.dart';
import 'package:hilody/src/platform/state/system_audio_provider.dart';
import 'package:hilody/src/playback/ui/sound/sound_output_section.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import 'sound_test_host.dart';

void main() {
  const section = SoundOutputSection();

  Future<RecordingSystemAudio> pumpOutput(
    WidgetTester tester,
    SystemAudioOutput out, {
    String? locale,
    Size size = const Size(412, 900),
    double textScale = 1,
    bool switcherOpens = true,
  }) async {
    final audio = RecordingSystemAudio(
      output: out,
      switcherOpens: switcherOpens,
    );
    final host = await pumpSound(
      tester,
      section,
      locale: locale,
      size: size,
      textScale: textScale,
      overrides: [systemAudioProvider.overrideWithValue(audio)],
    );
    await host.run(tester, () async {});
    return audio;
  }

  final kinds = <(SystemAudioOutput, IconData, String, String?)>[
    (
      output(SystemAudioOutputKind.speaker),
      KIcons.outputPhone,
      'Phone speaker',
      null,
    ),
    (
      output(SystemAudioOutputKind.wired),
      KIcons.outputDevice,
      'Wired headphones',
      null,
    ),
    (
      output(SystemAudioOutputKind.bluetooth, 'Sony WH-1000XM5'),
      KIcons.outputBluetooth,
      'Sony WH-1000XM5',
      'Bluetooth',
    ),
    (
      output(SystemAudioOutputKind.usb, 'FiiO K5 Pro'),
      KIcons.outputUsb,
      'FiiO K5 Pro',
      'USB',
    ),
    (
      output(SystemAudioOutputKind.hdmi, 'LG HDR 4K'),
      KIcons.outputTv,
      'LG HDR 4K',
      'HDMI',
    ),
    (
      output(SystemAudioOutputKind.bluetooth),
      KIcons.outputBluetooth,
      'Bluetooth',
      null,
    ),
    (output(SystemAudioOutputKind.usb), KIcons.outputUsb, 'USB', null),
    (output(SystemAudioOutputKind.hdmi), KIcons.outputTv, 'HDMI', null),
    (output(SystemAudioOutputKind.other), KIcons.volume, 'Audio output', null),
    (
      output(SystemAudioOutputKind.other, 'Cast speaker'),
      KIcons.volume,
      'Cast speaker',
      null,
    ),
  ];

  for (final (out, icon, title, sub) in kinds) {
    testWidgets('${out.kind.name} ${out.name}: "$title" / ${sub ?? '-'}', (
      tester,
    ) async {
      await pumpOutput(tester, out);
      expect(find.text('Output'), findsOneWidget);
      expect(find.text(title), findsOneWidget);
      if (sub != null) expect(find.text(sub), findsOneWidget);
      expect(
        find.descendant(of: find.byType(KListRow), matching: find.byIcon(icon)),
        findsOneWidget,
      );
      expect(find.byIcon(KIcons.openInNew), findsOneWidget);
      expect(
        tester.getSize(find.byType(KListRow)).height,
        sub == null ? 56 : 56,
        reason: 'rows are 56 tall, with or without a second line',
      );
    });
  }

  testWidgets('a long name wraps and the row grows, no overflow', (
    tester,
  ) async {
    const long =
        'Living room Bluetooth speaker on the second floor JBL Charge 5 Wi-Fi';
    await pumpOutput(
      tester,
      output(SystemAudioOutputKind.bluetooth, long),
      size: const Size(360, 640),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(find.text(long), findsOneWidget);
    expect(tester.getSize(find.byType(KListRow)).height, greaterThan(56));
  });

  testWidgets(
    'the tap opens the system picker and says nothing when it opens',
    (tester) async {
      final audio = await pumpOutput(
        tester,
        output(SystemAudioOutputKind.speaker),
      );
      await tester.tap(find.text('Phone speaker'));
      await tester.pumpAndSettle();
      expect(audio.switcherCalls, 1);
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  testWidgets('a picker that cannot open says so in plain words', (
    tester,
  ) async {
    final audio = await pumpOutput(
      tester,
      output(SystemAudioOutputKind.speaker),
      switcherOpens: false,
    );
    await tester.tap(find.text('Phone speaker'));
    await pumpUntil(
      tester,
      () => audio.switcherCalls > 0,
      what: 'the output picker was asked to open',
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(audio.switcherCalls, 1);
    expect(
      find.descendant(
        of: find.byType(SoundOutputSection),
        matching: find.text("Couldn't open the output picker."),
      ),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a name the phone does not give still reads well in Vietnamese', (
    tester,
  ) async {
    await pumpOutput(
      tester,
      output(SystemAudioOutputKind.speaker),
      locale: 'vi',
    );
    expect(find.text('Đầu ra'), findsOneWidget);
    expect(find.text('Loa điện thoại'), findsOneWidget);
  });

  for (final label in ['Linux', 'iOS']) {
    testWidgets('$label has no system output: no section at all', (
      tester,
    ) async {
      final host = await pumpSound(
        tester,
        section,
        overrides: [
          systemAudioProvider.overrideWithValue(
            RecordingSystemAudio(available: false),
          ),
        ],
      );
      await host.run(tester, () async {});
      expect(find.text('Output'), findsNothing);
      expect(find.byType(KListRow), findsNothing);
      expect(tester.getSize(find.byType(SoundOutputSection)).height, 0);
    });
  }

  testWidgets('while the phone is not read yet the section holds its height', (
    tester,
  ) async {
    final audio = RecordingSystemAudio(
      silent: true,
      output: output(SystemAudioOutputKind.speaker),
    );
    final host = await pumpSound(
      tester,
      section,
      overrides: [systemAudioProvider.overrideWithValue(audio)],
    );
    await host.run(tester, () async {});
    final loading = tester.getSize(find.byType(SoundOutputSection)).height;
    expect(find.text('Output'), findsOneWidget);
    expect(find.byType(KListRow), findsNothing);
    expect(
      find.byType(Text),
      findsOneWidget,
      reason: 'no text but the heading',
    );
    await host.run(tester, () async => audio.external(index: 3));
    expect(find.text('Phone speaker'), findsOneWidget);
    expect(
      tester.getSize(find.byType(SoundOutputSection)).height,
      loading + 0,
      reason: 'the sheet does not grow when the row arrives',
    );
  });
}
