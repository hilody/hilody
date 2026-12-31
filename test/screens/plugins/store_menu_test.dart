import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/screens/plugins/store/store_actions.dart';
import 'package:hilody/src/screens/plugins/store/store_menu.dart';
import 'package:hilody_ui/hilody_ui.dart' show buildHilodyTheme;
import 'package:material_ui/material_ui.dart';

import '../../library/ui/menus/menu_fakes.dart' show FakeFileManager;

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  for (final canReveal in [true, false]) {
    testWidgets('the log row needs a file manager (canReveal $canReveal)', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fileManagerProvider.overrideWithValue(
              FakeFileManager(canReveal: canReveal),
            ),
          ],
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => unawaited(
                    showStoreMenu(
                      context,
                      actions: const StoreActions(),
                      repoCount: 1,
                      onRefreshAll: () {},
                      viaKeyboard: false,
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.pluginsMenuInstallFile), findsOneWidget);
      expect(
        find.text(l10n.pluginsMenuLogsDesktop),
        canReveal ? findsOneWidget : findsNothing,
      );
      expect(find.text(l10n.appComingSoon), findsNothing);
    });
  }
}
