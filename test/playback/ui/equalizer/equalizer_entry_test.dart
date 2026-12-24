import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_compare_button.dart';
import 'package:hilody/src/playback/ui/sound/sound_panel.dart';
import 'package:hilody/src/playback/ui/sound/sound_replay_gain_row.dart';
import 'package:hilody/src/playback/ui/sound/sound_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ui_host.dart';
import 'equalizer_test_host.dart';

Future<UiHost> _pump(
  WidgetTester tester, {
  required Size size,
  required Future<void> Function(BuildContext) open,
}) async {
  final host = await pumpWithPlayer(
    tester,
    Builder(
      builder: (context) =>
          TextButton(onPressed: () => open(context), child: const Text('open')),
    ),
    size: size,
  );
  await tester.tap(find.text('open'));
  await settle(tester);
  return host;
}

Future<void> _set(
  WidgetTester tester,
  UiHost host,
  EqualizerState state,
) async {
  await host.run(
    tester,
    () => writeSetting(host.h.settings, equalizerSetting, state),
  );
  await settle(tester);
}

Finder get _page => find.byType(EqualizerCompareButton);

void main() {
  testWidgets('sheet: the row says the state and ← returns to the sheet', (
    tester,
  ) async {
    final host = await _pump(tester, size: phone, open: showSoundSheet);
    final row = find.text('Equalizer · Off');
    // Right above ReplayGain.
    expect(
      tester.getTopLeft(row).dy,
      lessThan(tester.getTopLeft(find.byType(SoundReplayGainRow)).dy),
    );
    await _set(tester, host, EqualizerState(enabled: true, preset: 'rock'));
    expect(find.text('Equalizer · Rock'), findsOneWidget);
    await _set(tester, host, EqualizerState(enabled: true, preset: null));
    await tester.tap(find.text('Equalizer · Edited'));
    await settle(tester);
    expect(_page, findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(_page, findsNothing);
    expect(find.byType(SoundSheet), findsOneWidget);
  });

  testWidgets('panel: opens the dialog, Esc returns to the panel', (
    tester,
  ) async {
    await _pump(
      tester,
      size: desktopSize,
      open: (context) => showSoundPanel(
        context,
        anchor: const Rect.fromLTWH(100, 20, 40, 40),
        viaKeyboard: false,
      ),
    );
    await tester.tap(find.text('Equalizer · Off'));
    await settle(tester);
    expect(_page, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(_page, findsNothing);
    expect(find.text('Equalizer · Off'), findsOneWidget);
  });
}
