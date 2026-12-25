import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('an extension builds a Settings page through the package', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: SettingsScaffold(
            title: 'Added page',
            children: [Text('added row')],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Added page'), findsOneWidget);
    expect(find.text('added row'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
