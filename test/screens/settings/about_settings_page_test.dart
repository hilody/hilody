import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/app_edition.dart';
import 'package:hilody_source_api/hilody_source_api.dart' show CloudSource;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/settings_host.dart';

class _Source extends Fake implements CloudSource {
  _Source(this.kind);

  @override
  final String kind;
}

CloudSourceEntry _entry(String kind, {String? said}) => CloudSourceEntry(
  source: _Source(kind),
  name: (_) => 'Name of $kind',
  shortName: (_) => kind,
  icon: KIcons.placeholder,
  hint: (_) => '',
  emptyText: (_) => '',
  accountPage: (_, {uid, prefill, setupPath}) => const SizedBox.shrink(),
  about: said == null ? null : (_) => (title: 'Example', text: said),
);

class _License implements LicenseService {
  final changesController = StreamController<void>.broadcast();
  var granted = false;

  @override
  LicenseStatus statusOf(ProFeature feature) =>
      granted ? LicenseStatus.granted : LicenseStatus.locked;

  @override
  Stream<void> get changes => changesController.stream;
}

void main() {
  testWidgets('free edition: name, edition, licence, native libraries', (
    tester,
  ) async {
    await pumpSettings(tester, location: SettingsPaths.about);
    expect(find.text('Hilody'), findsOneWidget);
    expect(find.text('Free edition'), findsOneWidget);
    expect(find.text('Hilody EULA'), findsOneWidget);
    expect(find.text('License'), findsOneWidget);
    expect(find.text('Open source licenses'), findsOneWidget);
    expect(find.text('Native libraries'), findsOneWidget);
    expect(find.text('bridge 0.1.0, media 0.1.0'), findsOneWidget);
  });

  testWidgets('pro override changes the edition line', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.about,
      overrides: [appEditionProvider.overrideWithValue(AppEdition.pro)],
    );
    expect(find.text('Hilody Pro'), findsOneWidget);
    expect(find.text('Free edition'), findsNothing);
  });

  testWidgets('the edition line follows the license while the app runs', (
    tester,
  ) async {
    final license = _License()..granted = true;
    addTearDown(license.changesController.close);
    await pumpSettings(
      tester,
      location: SettingsPaths.about,
      registry: ExtensionRegistry()..setLicenseService(license),
    );
    expect(find.text('Hilody Pro'), findsOneWidget);
    expect(find.text('Free edition'), findsNothing);

    license
      ..granted = false
      ..changesController.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Free edition'), findsOneWidget);
    expect(find.text('Hilody Pro'), findsNothing);
  });

  testWidgets('the licences row opens the licence page', (tester) async {
    await pumpSettings(tester, location: SettingsPaths.about);
    await tester.tap(find.text('Open source licenses'));
    await tester.pumpAndSettle();
    expect(find.text('Licenses'), findsWidgets);
  });

  testWidgets('the licences row is as tall as a settings row on a phone', (
    tester,
  ) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.about,
      size: const Size(393, 800),
    );
    final row = find.widgetWithText(SetupRowFrame, 'Open source licenses');
    expect(tester.getSize(row).height, greaterThanOrEqualTo(56));
  });
  for (final size in const [Size(360, 800), Size(1300, 800)]) {
    testWidgets('a section two sources share shows once, at $size', (
      tester,
    ) async {
      final registry = ExtensionRegistry()
        ..addCloudSource(_entry('fake-cloud', said: 'Uses the Example API.'))
        ..addCloudSource(_entry('fake-folder', said: 'Uses the Example API.'))
        ..addCloudSource(_entry('quiet'));
      await pumpSettings(
        tester,
        location: SettingsPaths.about,
        registry: registry,
        size: size,
        textScale: 2,
      );
      await tester.scrollUntilVisible(
        find.text('Uses the Example API.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Uses the Example API.'), findsOneWidget);
      expect(find.text('Example'), findsOneWidget);
      expect(find.textContaining('quiet'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
