import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/ui/favorite_heart_button.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/kanaru_ui_finders.dart';

Future<void> _pump(
  WidgetTester tester, {
  required bool favorite,
  VoidCallback? onPressed,
}) => tester.pumpWidget(
  MaterialApp(
    theme: buildKanaruTheme(brightness: Brightness.light),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Center(
        child: FavoriteHeartButton(favorite: favorite, onPressed: onPressed),
      ),
    ),
  ),
);

void main() {
  testWidgets('a favourite is toggled on and offers to remove it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, favorite: true, onPressed: () {});
    expect(byToggledState('Favorite'), findsOneWidget);
    final button = tester.widget<KIconButton>(find.byType(KIconButton));
    expect(button.tooltip, 'Remove from favorites');
    handle.dispose();
  });

  testWidgets('a track that is not a favourite is toggled off and offers to '
      'add it', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, favorite: false, onPressed: () {});
    expect(byToggledState('Favorite', on: false), findsOneWidget);
    final button = tester.widget<KIconButton>(find.byType(KIconButton));
    expect(button.tooltip, 'Add to favorites');
    handle.dispose();
  });

  testWidgets('a press reaches the caller', (tester) async {
    var presses = 0;
    await _pump(tester, favorite: false, onPressed: () => presses++);
    await tester.tap(find.byType(KIconButton));
    expect(presses, 1);
  });

  testWidgets('with no callback the button is not pressable', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, favorite: false);
    expect(byEnabledState('Favorite', enabled: false), findsOneWidget);
    handle.dispose();
  });
}
