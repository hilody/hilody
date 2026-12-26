import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/online/ui/cloud/accounts/unsupported_accounts.dart';
import 'package:hilody/src/online/ui/cloud/cloud_routes.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_cloud_source.dart';
import '../../support/memory_settings_store.dart';

typedef _Args = (String? uid, Object? prefill, String? setupPath);

class _AccountPage extends StatelessWidget {
  const _AccountPage(this.args);
  final _Args args;

  @override
  Widget build(BuildContext context) => const Text('third-account-page');
}

CloudSourceEntry _third() => CloudSourceEntry(
  source: FakeCloudSource(FakeCloudServer()),
  name: (_) => 'Third cloud',
  shortName: (_) => 'Third',
  icon: KIcons.placeholder,
  hint: (_) => '',
  emptyText: (_) => '',
  accountPage: (_, {uid, prefill, setupPath}) =>
      _AccountPage((uid, prefill, setupPath)),
);

Future<GoRouter> _pump(
  WidgetTester tester,
  ExtensionRegistry registry, {
  void Function()? afterRoutes,
}) async {
  final router = GoRouter(
    initialLocation: '/online',
    routes: [
      GoRoute(
        path: '/online',
        builder: (_, _) => const Scaffold(body: Text('online-root')),
        routes: cloudRoutes(registry),
      ),
    ],
  );
  addTearDown(router.dispose);
  afterRoutes?.call();
  final container = ProviderContainer.test(
    overrides: [
      extensionRegistryProvider.overrideWithValue(registry),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      cloudAccountsProvider.overrideWith((ref) => Stream.value(const [])),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> _go(
  WidgetTester tester,
  GoRouter router,
  String location, [
  Object? extra,
]) async {
  router.go(location, extra: extra);
  await tester.pumpAndSettle();
}

_Args _args(WidgetTester tester) =>
    tester.widget<_AccountPage>(find.byType(_AccountPage)).args;

void main() {
  const base = '/online/cloud/fake-cloud';

  testWidgets('the account routes build the page of the source', (
    tester,
  ) async {
    final router = await _pump(
      tester,
      ExtensionRegistry()..addCloudSource(_third()),
    );
    const prefill = AccountPrefill('fake-cloud', 'http://a.example', 'u');

    await _go(tester, router, '$base/accounts/add', prefill);
    expect(_args(tester), (null, prefill, null));

    await _go(tester, router, '/online');
    await _go(tester, router, '$base/accounts/add', 'something else');
    expect(_args(tester), (null, null, null));

    await _go(tester, router, '$base/accounts/a%2Fb');
    expect(_args(tester), ('a/b', null, null));
  });

  testWidgets('the list shows the source; an unknown kind goes to Online', (
    tester,
  ) async {
    final router = await _pump(
      tester,
      ExtensionRegistry()..addCloudSource(_third()),
    );
    await _go(tester, router, '$base/accounts');
    expect(find.text('Third'), findsOneWidget);

    await _go(tester, router, '/online/cloud/telegram/accounts/id');
    expect(find.byType(UnsupportedAccountPage), findsOneWidget);

    for (final path in [
      'accounts',
      'accounts/add',
      'album/uid/1',
      'artist/uid/1',
      'playlist/uid/1',
      'artist/uid/1/top-songs',
    ]) {
      await _go(tester, router, '/online/cloud/telegram/$path');
      expect(tester.takeException(), isNull, reason: path);
      expect(router.state.uri.path, '/online', reason: path);
    }
  });

  testWidgets('a source registered after the routes is reachable', (
    tester,
  ) async {
    final registry = ExtensionRegistry();
    final router = await _pump(
      tester,
      registry,
      afterRoutes: () => registry.addCloudSource(_third()),
    );
    await _go(tester, router, '$base/accounts/add');
    expect(find.text('third-account-page'), findsOneWidget);
  });
}
