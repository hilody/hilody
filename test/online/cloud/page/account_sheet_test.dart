import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/online/ui/cloud/account_sheet.dart';
import 'package:hilody/src/online/ui/cloud/page/cloud_lock_gate.dart';
import 'package:hilody/src/online/ui/cloud/page/cloud_page.dart';
import 'package:hilody/src/online/ui/online_root/online_source_root.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/cloud_kinds.dart';
import '../../../support/hilody_ui_finders.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';

CloudAccountView _account(String uid, String name, String url) => (
  uid: uid,
  kind: 'subsonic',
  name: name,
  account: 'user',
  root: url,
  addedAt: 1000,
  lastScanAt: null,
);

class _StaticNetwork implements NetworkCost {
  @override
  NetworkCostLevel get current => NetworkCostLevel.unmetered;

  @override
  Stream<NetworkCostLevel> get changes => const Stream.empty();

  @override
  Future<void> dispose() async {}
}

class _FakeSync extends Fake implements CloudSyncController {
  _FakeSync([this._statuses = const {}]);

  final Map<String, CloudSyncStatus> _statuses;

  @override
  CloudSyncStatus status(String uid) =>
      _statuses[uid] ?? const CloudSyncStatus(SyncPhase.idle);

  @override
  Stream<CloudSyncStatus> watch(String uid) => Stream.value(status(uid));
}

Future<({ProviderContainer container, List<String> pushed})> _pump(
  WidgetTester tester, {
  required List<CloudAccountView> accounts,
  Map<String, Object?> store = const {'online.cloudKind': 'subsonic'},
  Map<String, CloudSyncStatus> statuses = const {},
  double width = 412,
  bool locked = false,
}) async {
  tester.view.physicalSize = Size(width, 840);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final settings = MemorySettingsStore();
  for (final e in store.entries) {
    await settings.write(e.key, e.value);
  }
  final container = ProviderContainer(
    overrides: [
      extensionRegistryProvider.overrideWithValue(testCloudRegistry),
      settingsStoreProvider.overrideWithValue(settings),
      networkCostProvider.overrideWithValue(_StaticNetwork()),
      cloudSyncProvider.overrideWithValue(_FakeSync(statuses)),
      cloudAccountsProvider.overrideWith((ref) => Stream.value(accounts)),
      installedPluginsProvider.overrideWith(
        (ref) => Stream.value(const <PluginRow>[]),
      ),
      pluginActivityProvider.overrideWith((ref) => const Stream.empty()),
      pluginStreamingUnlockedProvider.overrideWithValue(false),
      if (locked)
        cloudSourceBlockProvider.overrideWith(
          (ref, kind) => CloudSourceBlock.locked,
        ),
    ],
  );
  addTearDown(container.dispose);

  final pushed = <String>[];
  final router = GoRouter(
    initialLocation: '/online',
    routes: [
      GoRoute(
        path: '/online',
        builder: (_, _) => const Scaffold(body: OnlineSourceRoot()),
        routes: [
          GoRoute(
            path: 'cloud/:kind/accounts',
            builder: (_, s) {
              pushed.add(s.uri.toString());
              return const Scaffold(body: Text('accounts-list'));
            },
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (container: container, pushed: pushed);
}

void main() {
  testWidgets('holding the cloud icon opens the account sheet', (tester) async {
    await _pump(tester, accounts: [_account('a1', 'Gonic', 'http://g.local')]);
    final icon = find.byWidgetPredicate(
      (w) => w is KIconButton && w.onLongPress != null,
    );
    expect(
      [
        for (final a
            in tester.widget<KIconButton>(icon).customSemanticsActions!.keys)
          a.label,
      ],
      ['Đổi tài khoản Subsonic'],
    );
    await tester.longPress(icon);
    await tester.pumpAndSettle();
    expect(find.text('Tài khoản Subsonic'), findsOneWidget);
  });

  testWidgets('with no account the cloud icon has no hold', (tester) async {
    await _pump(tester, accounts: const []);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is KIconButton &&
            (w.onLongPress != null || w.customSemanticsActions != null),
      ),
      findsNothing,
    );
  });

  testWidgets('a locked cloud source has no hold on its icon', (tester) async {
    await _pump(
      tester,
      accounts: [_account('a1', 'Gonic', 'http://g.local')],
      locked: true,
    );
    expect(find.byType(CloudLockedView), findsOneWidget);
    final icon = find.byWidgetPredicate(
      (w) => w is KIconButton && w.icon == subsonicKind.icon,
    );
    expect(tester.widget<KIconButton>(icon).onLongPress, isNull);
    expect(tester.widget<KIconButton>(icon).customSemanticsActions, isNull);
    await tester.longPress(icon);
    await tester.pumpAndSettle();
    expect(find.text('Tài khoản Subsonic'), findsNothing);
  });

  final fiveAccounts = [
    _account('a1', 'Navidrome Home', 'http://192.168.1.10:4533'),
    _account('a2', 'Gonic', 'http://192.168.1.11:4747'),
    _account('a3', 'Office Server', 'https://music.office.local'),
    _account('a4', 'Raspberry Pi', 'http://192.168.1.14:4533'),
    _account('a5', 'Airsonic Old', 'http://192.168.1.15:4040'),
  ];

  testWidgets(
    'mobile sheet shows 3 recent accounts with viewed first, selected without check mark, error line, and manage link with total count',
    (tester) async {
      final handle = tester.ensureSemantics();
      final env = await _pump(
        tester,
        accounts: fiveAccounts,
        store: {
          'online.cloudKind': 'subsonic',
          'cloud.accounts': {
            'used': {'a1': 500, 'a2': 400, 'a3': 300, 'a4': 100, 'a5': 50},
            'view': {'subsonic': 'a4'},
          },
        },
        statuses: const {'a2': CloudSyncStatus(SyncPhase.needsLogin)},
      );

      expect(find.byType(CloudPage), findsOneWidget);
      await tester.tap(
        byIconButton(
          'Tài khoản Subsonic: đang xem Raspberry Pi. Đổi tài khoản',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tài khoản Subsonic'), findsOneWidget);
      // Viewed account (a4) is first, followed by top 2 recent (a1, a2).
      expect(find.text('Raspberry Pi'), findsOneWidget);
      expect(find.text('Navidrome Home'), findsOneWidget);
      expect(find.text('Gonic'), findsOneWidget);
      expect(find.text('Office Server'), findsNothing);
      expect(find.text('Airsonic Old'), findsNothing);

      // Selected row has isSelected semantics, no check mark.
      expect(bySemanticsSelected('Raspberry Pi'), findsOneWidget);
      expect(bySemanticsSelected('Navidrome Home'), findsNothing);
      expect(find.byType(KCheckMark), findsNothing);

      // Order: viewed (a4) above a1 above a2.
      expect(
        tester.getTopLeft(find.text('Raspberry Pi')).dy,
        lessThan(tester.getTopLeft(find.text('Navidrome Home')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Navidrome Home')).dy,
        lessThan(tester.getTopLeft(find.text('Gonic')).dy),
      );

      // Account needing sign-in shows its red status line.
      expect(find.text('Cần đăng nhập lại'), findsOneWidget);

      // Footer shows total count (5) even though only 3 rows are listed.
      expect(find.text('Quản lý tài khoản (5)'), findsOneWidget);

      // Selecting another account switches viewed account, updates hint, closes.
      await tester.tap(find.text('Navidrome Home'));
      await tester.pumpAndSettle();
      expect(find.text('Tài khoản Subsonic'), findsNothing);
      expect(find.text('Tìm trên Navidrome Home'), findsOneWidget);
      expect(
        env.container.read(cloudAccountPrefsProvider).view['subsonic'],
        'a1',
      );
      handle.dispose();
    },
  );

  testWidgets('manage link navigates to account list page', (tester) async {
    final env = await _pump(tester, accounts: fiveAccounts.take(2).toList());
    await tester.tap(
      byIconButton(
        'Tài khoản Subsonic: đang xem Navidrome Home. Đổi tài khoản',
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Quản lý tài khoản (2)'));
    await tester.pumpAndSettle();
    expect(env.pushed, ['/online/cloud/subsonic/accounts']);
    expect(find.text('accounts-list'), findsOneWidget);
  });

  testWidgets(
    'desktop opens anchored panel at desktop width under account button and Escape closes it',
    (tester) async {
      final shortAccounts = [
        _account('a1', '127.0.0.1', 'http://127.0.0.1:4543'),
      ];
      await _pump(tester, width: 1300, accounts: shortAccounts);
      await tester.tap(
        byIconButton('Tài khoản Subsonic: đang xem 127.0.0.1. Đổi tài khoản'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Tài khoản Subsonic'), findsOneWidget);
      expect(find.text('Quản lý tài khoản (1)'), findsOneWidget);

      final panelMaterial = find
          .ancestor(
            of: find.text('Tài khoản Subsonic'),
            matching: find.byWidgetPredicate(
              (w) => w is Material && w.elevation == 3,
            ),
          )
          .first;
      expect(
        tester.getSize(panelMaterial).width,
        closeTo(desktopCloudAccountPanelWidth, 0.5),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Tài khoản Subsonic'), findsNothing);
    },
  );

  testWidgets(
    'selecting an account after opener unmounts does not throw on disposed ref',
    (tester) async {
      tester.view.physicalSize = const Size(412, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final settings = MemorySettingsStore();
      final container = ProviderContainer(
        overrides: [
          extensionRegistryProvider.overrideWithValue(testCloudRegistry),
          settingsStoreProvider.overrideWithValue(settings),
          cloudSyncProvider.overrideWithValue(_FakeSync()),
        ],
      );
      addTearDown(container.dispose);

      final mountedOpener = ValueNotifier<bool>(true);
      addTearDown(mountedOpener.dispose);
      final anchor = GlobalKey();
      final accounts = fiveAccounts.take(2).toList();
      Future<void>? sheetFuture;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            locale: const Locale('vi'),
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: mountedOpener,
                builder: (_, show, _) => show
                    ? Consumer(
                        builder: (context, ref, _) => TextButton(
                          key: anchor,
                          onPressed: () {
                            sheetFuture = showCloudAccountSheet(
                              context,
                              ref,
                              kind: subsonicKind,
                              anchor: anchor,
                              kindAccounts: accounts,
                              viewedUid: accounts.first.uid,
                            );
                          },
                          child: const Text('open-sheet'),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('open-sheet'));
      await tester.pumpAndSettle();
      expect(find.text('Tài khoản Subsonic'), findsOneWidget);

      // Unmount the opener Consumer while the bottom sheet is open.
      mountedOpener.value = false;
      await tester.pump();

      await tester.tap(find.text('Gonic'));
      await tester.pumpAndSettle();
      await sheetFuture;
      expect(tester.takeException(), isNull);
    },
  );
}
