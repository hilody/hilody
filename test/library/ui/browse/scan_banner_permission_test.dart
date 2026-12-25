import 'dart:async';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/library/ui/browse/scan_banner.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody/src/platform/state/media_permissions_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../screens/home/support/home_host.dart' show FakeMediaPermissions;
import '../../../support/fake_scan_commands.dart';

const _localFolder = MusicFolder(
  sourceId: 1,
  sourceUid: 'local-1',
  root: '/storage/emulated/0/Music',
  volume: StorageVolume(
    root: '/storage/emulated/0',
    kind: StorageVolumeKind.internal,
  ),
  name: 'Music',
);

Future<AppLocalizations> _pump(
  WidgetTester tester,
  FakeMediaPermissions permissions,
  FakeScanCommands scans,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        mediaPermissionsProvider.overrideWithValue(permissions),
        libraryScanCommandsProvider.overrideWithValue(scans),
        scanStatusProvider.overrideWith(
          (ref) => Stream.value(const ScanFailed('permission')),
        ),
        musicFoldersProvider.overrideWith(
          (ref) => Stream.value(const [_localFolder]),
        ),
      ],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: ScanBanner()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return AppLocalizations.of(tester.element(find.byType(ScanBanner)));
}

Future<void> _leaveAndReturn(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a grant asks once and scans once', (tester) async {
    final permissions = FakeMediaPermissions(FakeMediaPermissions.missing)
      ..afterRequest = FakeMediaPermissions.granted
      ..gate = Completer<void>();
    final scans = FakeScanCommands();
    final l10n = await _pump(tester, permissions, scans);

    await tester.tap(find.text(l10n.libraryGrantPermission));
    await tester.tap(find.text(l10n.libraryGrantPermission));
    permissions.gate!.complete();
    await tester.pumpAndSettle();
    expect(permissions.requests, 1);
    expect(scans.rescans, 1);

    await _leaveAndReturn(tester);
    expect(scans.rescans, 1);
  });

  testWidgets('a refusal keeps the strip and scans nothing', (tester) async {
    final permissions = FakeMediaPermissions(FakeMediaPermissions.missing);
    final scans = FakeScanCommands();
    final l10n = await _pump(tester, permissions, scans);

    await tester.tap(find.text(l10n.libraryGrantPermission));
    await tester.pumpAndSettle();
    expect(find.text(l10n.libraryPermissionMissing), findsOneWidget);
    expect(scans.rescans, 0);

    await tester.tap(find.text(l10n.libraryGrantPermission));
    await tester.pumpAndSettle();
    expect(permissions.requests, 2);
  });

  testWidgets(
    'blocked for good opens the settings; coming back with the permission '
    'scans',
    (tester) async {
      final permissions = FakeMediaPermissions(FakeMediaPermissions.blocked);
      final scans = FakeScanCommands();
      final l10n = await _pump(tester, permissions, scans);

      await tester.tap(find.text(l10n.homePermissionOpenSettings));
      await tester.pumpAndSettle();
      expect(permissions.settingsOpened, 1);
      expect(permissions.requests, 0);

      permissions.state = FakeMediaPermissions.granted;
      await _leaveAndReturn(tester);
      expect(scans.rescans, 1);
    },
  );
}
