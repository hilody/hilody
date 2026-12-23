import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/domain/variables/variable_catalog.dart';
import 'package:hilody/src/ai/ui/ai_builtin_texts.dart';
import 'package:hilody/src/screens/settings/ui/ai/variable_chip_row.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('an excluded variable has no chip', (tester) async {
    final inserted = <AiVariable>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: VariableChipRow(
            exclude: const {AiVariable.input},
            onInsert: inserted.add,
          ),
        ),
      ),
    );

    expect(find.text(variableToken(AiVariable.input)), findsNothing);
    await tester.tap(find.text(variableToken(AiVariable.queue)));
    expect(inserted, [AiVariable.queue]);
  });
}
