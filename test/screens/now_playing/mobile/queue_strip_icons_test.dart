import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/ui_host.dart';
import '../../../support/icon_button_finders.dart';

void main() {
  // The strip's Next glyph is the Now Playing size at t = 0 and the mini
  // player size at t = 1, and moves linearly between them.
  for (final (t, size) in [
    (0.0, KIconSize.lg),
    (0.5, (KIconSize.lg + KIconSize.md) / 2),
    (1.0, KIconSize.md),
  ]) {
    testWidgets('strip Next glyph at t = $t is $size', (tester) async {
      await pumpWithPlayer(tester, Center(child: StripNext(t: t)));
      expect(tester.widget<KIconButton>(byIconButton('Next')).size, size);
    });
  }

  // A prominent source (Now Playing) draws Next in onSurface and the strip in
  // onSurfaceVariant; the flying one blends with t. Any other source keeps the
  // quiet colour all the way.
  for (final t in [0.0, 0.25, 0.5, 0.75, 1.0]) {
    testWidgets('strip Next colour at t = $t, prominent and not', (
      tester,
    ) async {
      await pumpWithPlayer(
        tester,
        Column(
          children: [
            StripNext(
              t: t,
              from: const FlightLook(
                coverRadius: KRadius.lg,
                prominentNext: true,
              ),
            ),
            StripNext(
              t: t,
              from: const FlightLook(
                coverRadius: KRadius.md,
                prominentNext: false,
              ),
            ),
          ],
        ),
      );
      final scheme = Theme.of(tester.element(find.byType(Column))).colorScheme;
      final buttons = byIconButton('Next');
      expect(
        glyphColorOf(tester, buttons.at(0)),
        Color.lerp(scheme.onSurfaceVariant, scheme.onSurface, 1 - t),
      );
      expect(glyphColorOf(tester, buttons.at(1)), scheme.onSurfaceVariant);
    });
  }
}
