import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Widget _overlay({required KPlayMark mark}) => Center(
  child: SizedBox.square(
    dimension: 56,
    child: KPlayingOverlay(
      mark: mark,
      radius: const BorderRadius.all(Radius.circular(10)),
    ),
  ),
);

void main() {
  testWidgets('a white mark, bars while playing', (tester) async {
    await tester.pumpWidget(host(_overlay(mark: KPlayMark.playing)));
    final icon = tester.widget<KEqualizerIcon>(find.byType(KEqualizerIcon));
    expect(icon.mark, KPlayMark.playing);
    expect(icon.color, Colors.white);
    // Bars are painted, not the play glyph.
    expect(find.byIcon(KIcons.play), findsNothing);
  });

  testWidgets('the play glyph while paused', (tester) async {
    await tester.pumpWidget(host(_overlay(mark: KPlayMark.paused)));
    expect(
      tester.widget<KEqualizerIcon>(find.byType(KEqualizerIcon)).mark,
      KPlayMark.paused,
    );
    expect(find.byIcon(KIcons.play), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('a 45 % scrim with the radius (${brightness.name})', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(_overlay(mark: KPlayMark.playing), brightness: brightness),
      );
      final scheme = buildKanaruTheme(brightness: brightness).colorScheme;
      final box = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(KPlayingOverlay),
          matching: find.byType(DecoratedBox),
        ),
      );
      final deco = box.decoration as BoxDecoration;
      expect(deco.color, scheme.scrim.withValues(alpha: 0.45));
      expect(deco.borderRadius, const BorderRadius.all(Radius.circular(10)));
    });
  }
}
