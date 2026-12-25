import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/ui/library_settings_links.dart';
import 'package:hilody/src/screens/settings/ui/library/cloud_settings_section.dart';
import 'package:hilody/src/screens/settings/ui/library/scan_rules_block.dart';
import 'package:hilody/src/screens/settings/ui/settings_scaffold.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_local_copies_ui.dart';
import 'library_host.dart';

double _gap(WidgetTester tester) =>
    tester.getTopLeft(find.byType(ScanRulesBlock)).dy -
    tester.getBottomLeft(find.byType(CloudSettingsSection)).dy;

void main() {
  testWidgets('the block sits under the cloud block and follows available', (
    tester,
  ) async {
    // The page's own gap between two blocks: nothing of the slot adds to it.
    const without = SettingsScaffold.blockGap;
    final available = ValueNotifier(false);
    await openLibrary(
      tester,
      overrides: [
        localCopiesUiProvider.overrideWithValue(fakeLocalCopiesUi(available)),
      ],
    );
    expect(find.text('offline block'), findsNothing);
    expect(_gap(tester), without);
    available.value = true;
    await tester.pumpAndSettle();
    final top = tester.getTopLeft(find.text('offline block')).dy;
    expect(
      top,
      greaterThan(tester.getBottomLeft(find.byType(CloudSettingsSection)).dy),
    );
    expect(top, lessThan(tester.getTopLeft(find.byType(ScanRulesBlock)).dy));
    available.value = false;
    await tester.pumpAndSettle();
    expect(find.text('offline block'), findsNothing);
    expect(_gap(tester), without);
  });

  testWidgets('the Offline location scrolls the block into view', (
    tester,
  ) async {
    await openLibrary(
      tester,
      location: librarySettingsOfflineLocation,
      // Too low to show the block without scrolling.
      size: const Size(400, 300),
      overrides: [
        localCopiesUiProvider.overrideWithValue(
          fakeLocalCopiesUi(ValueNotifier(true)),
        ),
      ],
    );
    final block = tester.getRect(find.text('offline block'));
    expect(block.top, greaterThanOrEqualTo(0));
    expect(block.bottom, lessThanOrEqualTo(300));
  });

  testWidgets('a block that throws leaves the page', (tester) async {
    await openLibrary(
      tester,
      overrides: [
        localCopiesUiProvider.overrideWithValue(
          LocalCopiesUi(
            available: ValueNotifier(true),
            settingsBlock: (_) => throw StateError('boom'),
          ),
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(ScanRulesBlock), findsOneWidget);
  });
}
