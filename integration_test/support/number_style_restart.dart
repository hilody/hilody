import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/platform/data/json_settings_store.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/screens/settings/state/display_settings.dart';
import 'package:kanaru/src/screens/settings/ui/library/number_style_row.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'number_style_picker_steps.dart' show numberStyleName;

/// The value written in `settings.json` under `library.number_style`.
String? storedNumberStyle(File file) {
  if (!file.existsSync()) return null;
  final match = RegExp(r'"library\.number_style"\s*:\s*"([^"]*)"')
      .firstMatch(file.readAsStringSync());
  return match?.group(1);
}

/// Opens [file] as a new store, with a container of its own and a new tree
/// holding only the Library settings row: nothing of the app that wrote the
/// value is alive, so the value can only come from the file.
class ReopenedSettings {
  ReopenedSettings._(this.file, this.container);

  final File file;
  final ProviderContainer container;

  static Future<ReopenedSettings> open(WidgetTester tester, File file) async {
    final store = await tester.runAsync(() => JsonSettingsStore.open(file));
    final container = ProviderContainer(
      overrides: [settingsStoreProvider.overrideWithValue(store!)],
    );
    return ReopenedSettings._(file, container);
  }

  KRowNumberStyle get style => container.read(numberStyleProvider);

  /// Draws the settings row on the reopened store (light or dark).
  Future<void> pumpRow(WidgetTester tester, Brightness brightness) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildKanaruTheme(brightness: brightness),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: NumberStyleRow()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  AppLocalizations l10n(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(NumberStyleRow)));

  /// The value line the drawn row shows.
  String rowValue(WidgetTester tester) {
    final value = find.descendant(
      of: find.byType(SetupValueRow),
      matching: find.text(numberStyleName(l10n(tester), style)),
    );
    expect(value, findsOneWidget, reason: 'the row shows the stored style');
    return tester.widget<Text>(value).data!;
  }

  /// Puts the raw stored value [original] back (null: not stored) and
  /// waits until the file has it.
  Future<void> restore(WidgetTester tester, Object? original) async {
    final store = container.read(settingsStoreProvider);
    await tester.runAsync(() async {
      await store.write(numberStyleSetting.key, original);
      await store.flush();
    });
    expect(
      storedNumberStyle(file),
      original,
      reason: 'the original value is back in the file',
    );
  }

  /// Removes the tree first: a mounted row must not outlive its container.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  }
}
