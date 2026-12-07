import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/online/ui/online_root/no_source_page.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the empty state centres above the dock, not behind it', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildKanaruTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: NoSourcePage(onSources: () {}, focusNode: focus),
          ),
        ),
      ),
    );
    final content = tester.getRect(find.byIcon(KIcons.online)).center.dy;
    // The mobile shell reports the dock as bottom media padding.
    tester.view.padding = const FakeViewPadding(bottom: 120);
    addTearDown(tester.view.resetPadding);
    await tester.pumpAndSettle();
    // The content moves up by half the dock: it centres in what is left.
    expect(
      tester.getRect(find.byIcon(KIcons.online)).center.dy,
      closeTo(content - 60, 0.5),
    );
  });
}
