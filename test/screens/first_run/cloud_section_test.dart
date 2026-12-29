import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/screens/first_run/first_run_registration.dart';

import '../../support/cloud_kinds.dart';
import '../../support/memory_settings_store.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../support/fake_cloud_source.dart';
import 'support/first_run_host.dart';

void main() {
  testWidgets('a server alone enables setup without local media permission', (
    t,
  ) async {
    final registry = ExtensionRegistry();
    registerFirstRun(registry);
    final router = GoRouter(
      initialLocation: '/welcome',
      routes: registry.routes,
      redirect: (_, s) => s.uri.path == '/welcome' ? null : '/welcome',
    );
    addTearDown(router.dispose);
    await pumpFirstRun(
      t,
      child: Router.withConfig(config: router),
      settings: MemorySettingsStore()..write('app.language', 'vi'),
      android: true,
      overrides: [
        extensionRegistryProvider.overrideWithValue(testCloudRegistry),
        cloudAccountsProvider.overrideWith(
          (_) => Stream.value([
            (
              uid: 'x',
              kind: 'subsonic',
              name: 'Navidrome nhà',
              account: 'an',
              root: 'https://nas',
              addedAt: 1,
              lastScanAt: null,
            ),
          ]),
        ),
        cloudStatusProvider.overrideWith(
          (_, _) => Stream.value(const CloudSyncStatus(SyncPhase.idle)),
        ),
      ],
    );
    final next = t.widget<SetupNextButton>(find.byType(SetupNextButton));
    expect(next.visible, true);
    expect(next.onPressed, isNotNull);
    expect(
      find.text('Subsonic / Navidrome hoặc WebDAV (Nextcloud, Synology…).'),
      findsOneWidget,
    );
    expect(find.text('Navidrome nhà'), findsOneWidget);
    expect(find.text('Kết nối được'), findsOneWidget);
    await t.tap(find.text('Kết nối server'));
    await t.pumpAndSettle();
    expect(find.text('Chọn loại server của bạn.'), findsOneWidget);
    expect(find.text('Subsonic / Navidrome'), findsOneWidget);
    expect(find.text('WebDAV'), findsOneWidget);
    await t.tap(find.text('Subsonic / Navidrome'));
    await t.pumpAndSettle();
    expect(find.text('Kiểm tra và thêm'), findsOneWidget);
    expect(router.state.uri.path, '/welcome');
    router.pop();
    await t.pumpAndSettle();
    expect(find.text('Kết nối server'), findsOneWidget);
  });

  testWidgets('an account of an unknown source shows nothing', (t) async {
    final registry = ExtensionRegistry();
    registerFirstRun(registry);
    final router = GoRouter(
      initialLocation: '/welcome',
      routes: registry.routes,
      redirect: (_, s) => s.uri.path == '/welcome' ? null : '/welcome',
    );
    addTearDown(router.dispose);
    await pumpFirstRun(
      t,
      child: Router.withConfig(config: router),
      settings: MemorySettingsStore()..write('app.language', 'vi'),
      android: true,
      overrides: [
        extensionRegistryProvider.overrideWithValue(testCloudRegistry),
        cloudAccountsProvider.overrideWith(
          (_) => Stream.value([
            (
              uid: 'x',
              kind: 'other',
              name: 'Kho lạ',
              account: 'an',
              root: '',
              addedAt: 1,
              lastScanAt: null,
            ),
          ]),
        ),
        cloudStatusProvider.overrideWith(
          (_, _) => Stream.value(const CloudSyncStatus(SyncPhase.idle)),
        ),
      ],
    );
    expect(t.takeException(), isNull);
    expect(find.text('Kho lạ'), findsNothing);
    final next = t.widget<SetupNextButton>(find.byType(SetupNextButton));
    expect(next.visible, false);
  });

  testWidgets('a third source opens its own page in the first run', (t) async {
    final registry = ExtensionRegistry();
    registerFirstRun(registry);
    final router = GoRouter(
      initialLocation: '/welcome',
      routes: registry.routes,
      redirect: (_, s) => s.uri.path == '/welcome' ? null : '/welcome',
    );
    addTearDown(router.dispose);
    final sources = ExtensionRegistry()
      ..install(const [OnlineExtension()])
      ..addCloudSource(
        CloudSourceEntry(
          source: FakeCloudSource(FakeCloudServer()),
          name: (_) => 'Third cloud',
          shortName: (_) => 'Third',
          icon: KIcons.placeholder,
          hint: (_) => 'Third hint',
          emptyText: (_) => '',
          accountPage: (_, {uid, prefill, setupPath}) =>
              Text('third page for $setupPath'),
        ),
      );
    await pumpFirstRun(
      t,
      child: Router.withConfig(config: router),
      settings: MemorySettingsStore()..write('app.language', 'vi'),
      android: true,
      overrides: [
        extensionRegistryProvider.overrideWithValue(sources),
        cloudAccountsProvider.overrideWith((_) => Stream.value(const [])),
      ],
    );
    await t.tap(find.text('Kết nối server'));
    await t.pumpAndSettle();
    await t.tap(find.text('Third cloud'));
    await t.pumpAndSettle();
    expect(find.text('third page for /welcome'), findsOneWidget);
  });
}
