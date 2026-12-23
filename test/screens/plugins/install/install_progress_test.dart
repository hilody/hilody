import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';
import 'package:hilody/src/screens/plugins/install/install_progress.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

void main() {
  for (final (name, progress, title, live, value) in [
    ('waiting', null, 'Waiting…', true, null),
    (
      'downloading',
      const PrepareProgress(PrepareStage.downloading, done: 1, total: 4),
      'Downloading 25 %',
      false,
      0.25,
    ),
    (
      'checking',
      const PrepareProgress(PrepareStage.reading),
      'Checking the package…',
      true,
      1.0,
    ),
  ]) {
    testWidgets('$name: what is read out and how full the bar is', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: InstallProgress(
              progress: progress,
              file: false,
              checkLine: null,
              cancelLabel: 'Cancel',
              onCancel: () {},
            ),
          ),
        ),
      );
      final heading = tester.widget<Semantics>(
        find
            .ancestor(of: find.text(title), matching: find.byType(Semantics))
            .first,
      );
      expect(heading.properties.liveRegion, live);
      expect(
        tester.widget<KProgressBar>(find.byType(KProgressBar)).value,
        value,
      );
    });
  }
}
