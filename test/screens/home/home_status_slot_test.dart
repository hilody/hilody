import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/ui/scan/scan_progress_card.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show FilledButton;

import '../../library/home/state/fake_home_store.dart';
import 'support/home_host.dart';

const _missingTitle = 'Hilody can no longer read your music';

FakeHomeStore _store() => FakeHomeStore()
  ..hasTracksValue = true
  ..newest = DateTime(2026, 12, 8).millisecondsSinceEpoch
  ..recent = FakeHomeStore.ids(1, 3)
  ..added = FakeHomeStore.ids(100, 3);

/// The app leaves the front and comes back.
Future<void> _resume(WidgetTester tester) async {
  final binding = tester.binding;
  binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

void main() {
  group('permission card', () {
    testWidgets('shows when audio is missing; the shelves stay under it', (
      tester,
    ) async {
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: FakeMediaPermissions(FakeMediaPermissions.missing),
        scanStatus: const ScanRunning(
          phase: ScanPhase.tags,
          done: 1,
          total: 10,
        ),
      );
      expect(find.text(_missingTitle), findsOneWidget);
      expect(find.text('Allow'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
      // The scan card gives way to it.
      expect(find.byType(ScanProgressCard), findsNothing);
      expect(find.text('Recently played'), findsOneWidget);
      await endHome(tester, host);
    });

    testWidgets('is not drawn where the platform has no permission', (
      tester,
    ) async {
      final host = await pumpHome(tester, store: _store());
      expect(find.byType(ProgressNoticeCard), findsNothing);
      expect(find.text(_missingTitle), findsNothing);
      await endHome(tester, host);
    });

    testWidgets(
      'is not drawn for a cloud-only user with no local music folders',
      (tester) async {
        final host = await pumpHome(
          tester,
          store: _store(),
          permissions: FakeMediaPermissions(FakeMediaPermissions.missing),
          musicFolders: const [],
          scanStatus: const ScanFailed('permission'),
        );
        expect(find.byType(ProgressNoticeCard), findsNothing);
        expect(find.text(_missingTitle), findsNothing);
        expect(find.byType(ScanProgressCard), findsNothing);
        await endHome(tester, host);
      },
    );

    testWidgets('"Not now" hides it until the app starts again', (
      tester,
    ) async {
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: FakeMediaPermissions(FakeMediaPermissions.missing),
      );
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.text(_missingTitle), findsNothing);
      // Coming back to the front does not bring it back.
      await _resume(tester);
      expect(find.text(_missingTitle), findsNothing);
      await endHome(tester, host);

      final again = await pumpHome(
        tester,
        store: _store(),
        permissions: FakeMediaPermissions(FakeMediaPermissions.missing),
      );
      expect(find.text(_missingTitle), findsOneWidget);
      await endHome(tester, again);
    });

    testWidgets('"Allow" asks, and a grant hides the card and rescans once', (
      tester,
    ) async {
      final permissions = FakeMediaPermissions(FakeMediaPermissions.missing)
        ..afterRequest = FakeMediaPermissions.granted;
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: permissions,
      );
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      expect(permissions.requests, 1);
      expect(find.text(_missingTitle), findsNothing);
      expect(host.scan.rescans, 1);
      await _resume(tester);
      expect(host.scan.rescans, 1);
      await endHome(tester, host);
    });

    testWidgets('a refusal keeps the card and rescans nothing', (tester) async {
      final permissions = FakeMediaPermissions(FakeMediaPermissions.missing);
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: permissions,
      );
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      expect(find.text(_missingTitle), findsOneWidget);
      expect(host.scan.rescans, 0);
      await endHome(tester, host);
    });

    testWidgets('a second tap while a request runs asks nothing more', (
      tester,
    ) async {
      final permissions = FakeMediaPermissions(FakeMediaPermissions.missing)
        ..gate = Completer<void>();
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: permissions,
      );
      await tester.tap(find.text('Allow'));
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.tap(find.text('Allow'), warnIfMissed: false);
      await tester.pump();
      expect(permissions.requests, 1);
      permissions.gate!.complete();
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      await endHome(tester, host);
    });

    testWidgets('a request that throws leaves the card, no error', (
      tester,
    ) async {
      final permissions = FakeMediaPermissions(FakeMediaPermissions.missing)
        ..failure = StateError('channel');
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: permissions,
      );
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(_missingTitle), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
        reason: 'the user can try again',
      );
      await endHome(tester, host);
    });

    testWidgets('when Android no longer asks, the button opens the settings', (
      tester,
    ) async {
      final permissions = FakeMediaPermissions(FakeMediaPermissions.blocked);
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: permissions,
      );
      expect(find.text('Allow'), findsNothing);
      await tester.tap(find.text('Open app settings'));
      await tester.pumpAndSettle();
      expect(permissions.settingsOpened, 1);
      expect(permissions.requests, 0);
      await endHome(tester, host);
    });

    testWidgets('granting in the settings is noticed on return, once', (
      tester,
    ) async {
      final permissions = FakeMediaPermissions(FakeMediaPermissions.blocked);
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: permissions,
      );
      expect(find.text(_missingTitle), findsOneWidget);
      permissions.state = FakeMediaPermissions.granted;
      await _resume(tester);
      expect(find.text(_missingTitle), findsNothing);
      expect(host.scan.rescans, 1);
      await _resume(tester);
      expect(host.scan.rescans, 1);
      await endHome(tester, host);
    });

    testWidgets('a permission that stays missing on return does not flap', (
      tester,
    ) async {
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: FakeMediaPermissions(FakeMediaPermissions.missing),
      );
      await _resume(tester);
      await _resume(tester);
      expect(find.text(_missingTitle), findsOneWidget);
      expect(host.scan.rescans, 0);
      await endHome(tester, host);
    });
  });

  group('scan card', () {
    testWidgets('a failed scan shows Try again, which rescans', (tester) async {
      final host = await pumpHome(
        tester,
        store: _store(),
        scanStatus: const ScanFailed('io'),
      );
      expect(find.text('Could not scan the library'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(host.scan.rescans, 1);
      await endHome(tester, host);
    });

    testWidgets('put off, a failure for the missing permission shows no card', (
      tester,
    ) async {
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: FakeMediaPermissions(FakeMediaPermissions.missing),
        scanStatus: const ScanFailed('permission'),
      );
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.text(_missingTitle), findsNothing);
      expect(find.text('Could not scan the library'), findsNothing);
      await endHome(tester, host);
    });

    testWidgets('put off, another kind of failure still shows its card', (
      tester,
    ) async {
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: FakeMediaPermissions(FakeMediaPermissions.missing),
        scanStatus: const ScanFailed('io'),
      );
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.text('Could not scan the library'), findsOneWidget);
      await endHome(tester, host);
    });

    testWidgets('a stale permission failure shows once the permission is '
        'there', (tester) async {
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: FakeMediaPermissions(FakeMediaPermissions.granted),
        scanStatus: const ScanFailed('permission'),
      );
      // Nothing blocks the music now: the failure is shown until the next
      // scan replaces it.
      expect(find.text('Could not scan the library'), findsOneWidget);
      await endHome(tester, host);
    });

    testWidgets('the permission card takes the place of the failed card', (
      tester,
    ) async {
      final host = await pumpHome(
        tester,
        store: _store(),
        permissions: FakeMediaPermissions(FakeMediaPermissions.missing),
        scanStatus: const ScanFailed('permission'),
      );
      expect(find.text(_missingTitle), findsOneWidget);
      expect(find.text('Could not scan the library'), findsNothing);
      await endHome(tester, host);
    });
  });
}
