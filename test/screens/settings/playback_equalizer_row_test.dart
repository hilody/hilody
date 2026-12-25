import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_compare_button.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/settings_host.dart';

void main() {
  for (final size in const [Size(400, 1800), Size(1400, 1800)]) {
    testWidgets('the row above ReplayGain opens the equalizer at $size', (
      tester,
    ) async {
      final h = await pumpSettings(
        tester,
        location: SettingsPaths.playback,
        size: size,
        scaffold: true,
      );
      Finder row() => find.widgetWithText(SetupValueRow, 'Equalizer');
      expect(find.descendant(of: row(), matching: find.text('Off')), findsOne);
      expect(
        tester.getTopLeft(row()).dy,
        lessThan(tester.getTopLeft(find.text('ReplayGain')).dy),
      );
      await writeSetting(
        h.store,
        equalizerSetting,
        EqualizerState(enabled: true, preset: 'jazz'),
      );
      await tester.pumpAndSettle();
      expect(find.descendant(of: row(), matching: find.text('Jazz')), findsOne);
      await tester.tap(row());
      await tester.pumpAndSettle();
      expect(find.byType(EqualizerCompareButton), findsOne);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(EqualizerCompareButton), findsNothing);
      expect(row(), findsOne);
    });
  }
}
