import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/data/scan/scan_pipeline_types.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/home/home_store_provider.dart';
import 'package:hilody/src/library/state/scan/scan_controller.dart';
import 'package:hilody/src/library/state/scan/scan_startup.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/screens/ui/home_page.dart';
import 'package:hilody/src/screens/settings/ui/root/settings_root_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/home/state/fake_home_store.dart';
import '../support/app_harness.dart';
import '../support/fake_scan_commands.dart';
import 'home/support/home_host.dart';

void main() {
  group('startup work', () {
    testWidgets('is requested once after the first frame, not on rebuilds', (
      tester,
    ) async {
      var startups = 0;
      await pumpHilodyApp(
        tester,
        overrides: [
          scanStartupWorkProvider.overrideWithValue(() => startups++),
        ],
        settle: false,
      );
      expect(startups, 1);

      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(900, 700);
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(startups, 1);
    });

    testWidgets('a scripted scanner is left alone', (tester) async {
      // The harness pins the commands to a no-op implementation and the real
      // startup hook runs: it must not reach for the real controller.
      await pumpHilodyApp(tester);
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('with the real controller and setup done, the timers it arms '
        'end with the provider container', (tester) async {
      final timers = <Timer>[];
      var passes = 0;
      final controller = ScanController(
        runPass: (_, _, {required full}) async {
          passes++;
          return ScanOutcome();
        },
        runCoverMisses: (_, _, _) async => ScanOutcome(),
        isSetupDone: () => true,
        collectGarbage: () async {},
        collectCoverFiles: () async {},
        timer: (after, run) {
          final t = Timer(after, run);
          timers.add(t);
          return t;
        },
      );
      final container = ProviderContainer(
        overrides: [
          homeStoreProvider.overrideWithValue(FakeHomeStore()),
          libraryScanCommandsProvider.overrideWith((ref) {
            ref.onDispose(controller.dispose);
            return controller;
          }),
          scanStatusProvider.overrideWith((ref) => controller.status),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const HomePage(),
          ),
        ),
      );
      await tester.pump();
      expect(passes, 0);
      // The 2 s startup scan and the later collection are armed.
      expect(timers.where((t) => t.isActive), hasLength(2));

      // Going away cancels them (the binding also fails on a pending timer).
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      expect(timers.where((t) => t.isActive), isEmpty);
    });
  });

  testWidgets('the home body has its own ink layer', (tester) async {
    await pumpHilodyApp(tester);
    expect(
      find.ancestor(
        of: find.byType(CustomScrollView),
        matching: find.byType(KScrollInkSurface),
      ),
      findsOneWidget,
    );
  });

  group('scan card', () {
    testWidgets('shows progress from the scan status', (tester) async {
      await pumpHilodyApp(
        tester,
        scan: const ScanRunning(phase: ScanPhase.tags, done: 120, total: 242),
      );
      expect(find.text('Scanning the library'), findsOneWidget);
      expect(
        find.text('Reading tags and covers · 120 / 242 songs'),
        findsOneWidget,
      );
    });

    testWidgets('is absent while idle or listing', (tester) async {
      for (final status in <ScanStatus>[
        const ScanIdle(),
        const ScanRunning(phase: ScanPhase.listing, done: 0, total: 0),
      ]) {
        await pumpHilodyApp(tester, scan: status);
        expect(find.byType(ProgressNoticeCard), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a failure shows the failed card with Try again', (
      tester,
    ) async {
      final scanner = FakeScanCommands();
      await pumpHilodyApp(
        tester,
        scan: const ScanFailed('permission'),
        scanner: scanner,
      );
      expect(find.text('Could not scan the library'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(scanner.rescans, 1);
    });
  });

  group('day check', () {
    testWidgets(
      'runs on mount: a day that already turned re-reads the shelves',
      (tester) async {
        final control = await pumpHome(tester, store: FakeHomeStore());
        final steady = control.store.reads;
        await endHome(tester, control);

        var asked = 0;
        final host = await pumpHome(
          tester,
          store: FakeHomeStore(),
          clock: () => DateTime(2026, 12, 9 + (asked++ == 0 ? 0 : 1), 12),
        );
        expect(host.store.reads, greaterThan(steady));
        await endHome(tester, host);
      },
    );

    testWidgets('runs when the app comes back to the front', (tester) async {
      var day = 9;
      final host = await pumpHome(
        tester,
        store: FakeHomeStore(),
        clock: () => DateTime(2026, 12, day, 12),
      );
      final before = host.store.reads;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(host.store.reads, before, reason: 'same day: nothing to read');
      day = 10;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(host.store.reads, greaterThan(before));
      await endHome(tester, host);
    });

    testWidgets('the lifecycle listener goes away with the page', (
      tester,
    ) async {
      final host = await pumpHome(tester, store: FakeHomeStore());
      await tester.pumpWidget(const SizedBox());
      // A resume after the page is gone must not touch the disposed state.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(tester.takeException(), isNull);
      host.container.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('settings action', () {
    testWidgets('mobile Home has it and it opens Settings', (tester) async {
      await pumpHilodyApp(tester, width: 400);
      final action = find.byIcon(KIcons.settings);
      expect(action, findsOneWidget);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsRootPage), findsOneWidget);
    });

    testWidgets('desktop Home leaves it to the sidebar', (tester) async {
      await pumpHilodyApp(tester);
      expect(
        find.descendant(
          of: find.byType(PageHeader),
          matching: find.byIcon(KIcons.settings),
        ),
        findsNothing,
      );
    });
  });
}
