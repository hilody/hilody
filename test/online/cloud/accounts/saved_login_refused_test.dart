import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/online/ui/cloud/cloud_routes.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/cloud/fixture.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/memory_settings_store.dart';

class _Server extends Fixture {
  bool refuses = false;

  // A rename with a blank password sends no request, so the refusal comes from
  // the last step of that save.
  @override
  Future<void> touch(String uid) async {
    if (refuses) throw const SourceError(SourceErrorKind.authFailed);
    await super.touch(uid);
  }
}

/// The accounts pages of the app over [f], a real sync included.
Future<(GoRouter, ProviderContainer)> _open(WidgetTester t, _Server f) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(420, 1000);
  addTearDown(t.view.reset);
  final router = GoRouter(
    initialLocation: '/online',
    routes: [
      GoRoute(
        path: '/online',
        builder: (_, _) => const Scaffold(body: Text('home')),
        routes: cloudRoutes(testCloudRegistry),
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(f.db),
      extensionRegistryProvider.overrideWithValue(testCloudRegistry),
      cloudServicesOverride(
        limiter: HostLimiter(),
        metered: () => false,
        decode: (_, _) => throw UnsupportedError('No tags'),
        saveCover: (_) => throw UnsupportedError('No covers'),
      ),
      cloudAccountRepositoryProvider.overrideWithValue(f.repo),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      cloudSongCountProvider.overrideWith((_, _) => Stream.value(0)),
      cloudLibraryFoldersProvider.overrideWith(
        (_, _) => Stream.value(const []),
      ),
    ],
  );
  addTearDown(container.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: const Locale('vi'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => Scaffold(body: child),
      ),
    ),
  );
  await t.pumpAndSettle();
  return (router, container);
}

Future<void> _press(WidgetTester t, String label) async {
  final button = find.text(label);
  await t.ensureVisible(button);
  await t.pump();
  await t.tap(button);
  await t.pumpAndSettle();
}

Future<void> _close(WidgetTester t, ProviderContainer container) async {
  await t.pumpWidget(const SizedBox());
  container.invalidate(cloudSyncProvider);
  await t.pump();
}

void main() {
  testWidgets(
    'the server refusing the saved login on a rename asks for it again',
    (t) async {
      final f = _Server();
      addTearDown(f.db.close);
      final uid = await f.add('webdav');
      final (router, container) = await _open(t, f);
      router.push('/online/cloud/webdav/accounts/${Uri.encodeComponent(uid)}');
      await t.pumpAndSettle();
      final sync = container.read(cloudSyncProvider);
      expect(sync.status(uid).phase, SyncPhase.idle);

      f.refuses = true;
      // The display name alone; the password stays blank.
      await t.enterText(find.byType(EditableText).at(3), 'Home');
      await t.pump();
      await _press(t, 'Kiểm tra và lưu');

      expect(sync.status(uid).phase, SyncPhase.needsLogin);
      expect(find.text('Cần đăng nhập lại'), findsWidgets);
      await _close(t, container);
    },
  );

  testWidgets('adding a saved account again names it', (t) async {
    final f = _Server();
    addTearDown(f.db.close);
    await f.add('webdav');
    final (router, container) = await _open(t, f);
    router.push('/online/cloud/webdav/accounts/add');
    await t.pumpAndSettle();
    for (final (i, text) in ['https://host/dav', 'u', 'secret'].indexed) {
      await t.enterText(find.byType(EditableText).at(i), text);
    }
    await t.pump();
    await _press(t, 'Kiểm tra và thêm');

    expect(find.text('Tài khoản này đã có: Cloud'), findsOneWidget);
    await _close(t, container);
  });
}
