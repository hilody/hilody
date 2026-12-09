import 'package:material_ui/material_ui.dart' show CircularProgressIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/domain/media_permissions.dart';
import 'package:kanaru/src/playback/state/cover_providers.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/screens/first_run/state/first_run_gate.dart';
import 'package:kanaru/src/screens/first_run/ui/first_run_page.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fake_scan_commands.dart';
import 'support/first_run_host.dart';

String _path(ProviderContainer c) =>
    c.read(routerProvider).routeInformationProvider.value.uri.path;

SetupNextButton _button(WidgetTester tester) =>
    tester.widget<SetupNextButton>(find.byType(SetupNextButton));

/// The real app, router and gate, on the first-run page.
Future<ProviderContainer> _pump(
  WidgetTester tester, {
  double width = 1280,
}) => pumpKanaruApp(
  tester,
  width: width,
  scanner: FakeScanCommands(),
  firstRunRequired: coverMissesProvider.overrideWith((ref) => CoverMissSink()),
  overrides: platformOverrides(
    catalog: FakeCatalog()..suggestion = '/home/u/Music',
    permissions: FakePermissions(const MediaPermissionState.notApplicable()),
    android: false,
  ),
);

void main() {
  testWidgets('the ring is drawn on its own frame before the app is built, '
      'and the arrow never comes back', (tester) async {
    final c = await _pump(tester);
    expect(_path(c), firstRunPath);

    await tester.tap(find.byType(SetupNextButton));
    await tester.pump();
    // The frame after the tap: ring in view, still the setup page.
    expect(find.byType(FirstRunPage), findsOneWidget);
    expect(_path(c), firstRunPath);
    expect(_button(tester).busy, isTrue);
    final ring = tester.widget<CircularProgressIndicator>(
      find.descendant(
        of: find.byType(SetupNextButton),
        matching: find.byType(CircularProgressIndicator),
      ),
    );
    expect(ring.value, isNotNull, reason: 'a clear arc from the first frame');
    expect(find.byIcon(KIcons.arrowForward), findsNothing);

    // Every frame until the page is gone keeps the ring.
    for (var i = 0; i < 100; i++) {
      if (find.byType(FirstRunPage).evaluate().isEmpty) break;
      expect(_button(tester).busy, isTrue, reason: 'frame $i');
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(FirstRunPage), findsNothing);
    expect(_path(c), '/');
  });

  testWidgets('a second tap on the arrow right after the first does not land '
      'on the new page; a later one does', (tester) async {
    final c = await _pump(tester, width: 400);
    final arrow = tester.getCenter(find.byType(SetupNextButton));
    await tester.tap(find.byType(SetupNextButton));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_path(c), '/');

    await tester.tapAt(arrow);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_path(c), '/', reason: 'the tap fell into the change of pages');

    await tester.pump(const Duration(milliseconds: 900));
    await tester.tapAt(arrow);
    await tester.pumpAndSettle();
    expect(_path(c), isNot('/'), reason: 'a later tap is heard');
  });
}
