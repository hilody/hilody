import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/data/cloud/cloud_accounts_query.dart';
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/online/state/source/cloud_kind_setting.dart';
import 'package:hilody/src/online/ui/sheet/cloud_rows.dart';
import 'package:hilody/src/online/ui/sheet/online_sources_sheet.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cloud_kinds.dart';
import '../../support/fake_cloud_source.dart';
import '../../support/hilody_ui_finders.dart';
import '../../support/memory_settings_store.dart';
import '../ui/sources_sheet_support.dart';

CloudAccountView _account(String uid, String kind, String name) => (
  uid: uid,
  kind: kind,
  name: name,
  account: 'user',
  root: 'http://192.168.1.10:4533',
  addedAt: 1000,
  lastScanAt: null,
);

void main() {
  const audius = TestSource('id-audius', 'Audius');
  const youtube = TestSource('id-youtube', 'YouTube');
  const soundcloud = TestSource('id-soundcloud', 'SoundCloud');

  testWidgets(
    'tapping Subsonic or WebDAV sets active cloud kind without touching plugin slots',
    (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube, soundcloud],
        preferred: audius.id,
        cloudAccounts: [
          _account('sub-1', 'subsonic', 'Navidrome Home'),
          _account('sub-2', 'subsonic', 'Gonic'),
        ],
      );
      final slotsBefore = List<String>.of(env.recent);

      await env.open(tester);
      await tester.tap(find.text('Đám mây'));
      await tester.pumpAndSettle();

      expect(find.text('2 tài khoản'), findsOneWidget);
      expect(find.text('Nextcloud, Synology, rclone…'), findsOneWidget);

      await tester.tap(find.text('Subsonic / Navidrome'));
      await tester.pumpAndSettle();

      expect(env.container.read(cloudKindSettingProvider), 'subsonic');
      expect(env.results, [SourcesSheetResult.closed]);
      expect(env.recent, slotsBefore);
    },
  );

  testWidgets(
    'active cloud kind is selected with Đang dùng, no check mark, and plugins are unselected',
    (tester) async {
      final handle = tester.ensureSemantics();
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube],
        preferred: audius.id,
        store: const {'online.cloudKind': 'webdav'},
        cloudAccounts: [
          _account('sub-1', 'subsonic', 'Navidrome Home'),
          _account('dav-1', 'webdav', 'Nextcloud'),
        ],
      );

      await env.open(tester);
      // Sheet opens on the Cloud chip when a cloud kind is active.
      expect(bySemanticsSelected('WebDAV'), findsOneWidget);
      expect(bySemanticsSelected('Subsonic / Navidrome'), findsNothing);
      expect(find.text('Đang dùng'), findsOneWidget);
      expect(find.text('1 tài khoản'), findsOneWidget);
      expect(find.byType(KCheckMark), findsNothing);

      // Switching to Music chip: no plugin row is marked as in use.
      await tester.tap(find.text('Nguồn nhạc'));
      await tester.pumpAndSettle();
      expect(bySemanticsSelected('Audius'), findsNothing);
      expect(find.text('Đang dùng'), findsNothing);

      // Tapping an unlocked plugin clears cloudKind without altering Free slots.
      await tester.tap(find.text('Audius'));
      await tester.pumpAndSettle();
      expect(env.container.read(cloudKindSettingProvider), isNull);
      expect(env.current, audius.id);
      handle.dispose();
    },
  );

  testWidgets(
    'locked plugin stays refused while cloud kind is active and does not clear cloudKind',
    (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube, soundcloud],
        preferred: youtube.id,
        store: const {'online.cloudKind': 'subsonic'},
      );
      await env.open(tester);
      await tester.tap(find.text('Nguồn nhạc'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('SoundCloud'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(env.container.read(cloudKindSettingProvider), 'subsonic');
      expect(env.results, isEmpty);
    },
  );

  testWidgets(
    'picking a non-current unlocked plugin while cloud kind is active clears cloudKind and switches plugin',
    (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube],
        preferred: audius.id,
        store: const {'online.cloudKind': 'subsonic'},
      );
      await env.open(tester);
      await tester.tap(find.text('Nguồn nhạc'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('YouTube'));
      await tester.pumpAndSettle();

      expect(env.container.read(cloudKindSettingProvider), isNull);
      expect(env.current, youtube.id);
      expect(env.results, [SourcesSheetResult.closed]);
    },
  );

  testWidgets(
    'coming-soon cloud rows stay disabled with Pro badge in Free and hide Pro when unlocked',
    (tester) async {
      final handle = tester.ensureSemantics();
      final env = await pumpSheet(
        tester,
        sources: [audius],
        preferred: audius.id,
      );
      await env.open(tester);
      await tester.tap(find.text('Đám mây'));
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.text('Google Drive')),
        isSemantics(isEnabled: false, hasEnabledState: true),
      );
      expect(
        tester.getSemantics(find.text('Subsonic / Navidrome')),
        isSemantics(isEnabled: true, hasEnabledState: true),
      );
      expect(find.text('Pro'), findsNWidgets(3));

      await env.setUnlocked(tester, true);
      expect(find.text('Pro'), findsNothing);
      handle.dispose();
    },
  );

  testWidgets('a stored kind without a source counts as none and stays', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final env = await pumpSheet(
      tester,
      sources: [audius, youtube],
      preferred: audius.id,
      store: const {'online.cloudKind': 'telegram'},
    );
    await env.open(tester);
    // The sheet is on the music chip.
    expect(bySemanticsSelected('Audius'), findsOneWidget);
    expect(find.text('Đang dùng'), findsOneWidget);

    await tester.tap(find.text('YouTube'));
    await tester.pumpAndSettle();
    expect(env.current, youtube.id);
    expect(
      env.container.read(settingsStoreProvider).read('online.cloudKind'),
      'telegram',
    );
    handle.dispose();
  });

  testWidgets(
    'a third registered source has its row before the announced ones',
    (tester) async {
      final registry = _withThirdSource();
      final l10n = lookupAppLocalizations(const Locale('vi'));
      await pumpSheet(
        tester,
        // Six plugins, so the sheet shows its filter.
        sources: [for (var i = 0; i < 6; i++) TestSource('id-$i', 'Plugin $i')],
        registry: registry,
        height: 1200,
      );
      await tester.tap(find.text('open sheet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đám mây'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining(l10n.onlineSourcesCount(6), findRichText: true),
        findsOneWidget,
      );
      expect(rowOrder(tester, ['Google Drive', 'Third cloud', 'WebDAV']), [
        'WebDAV',
        'Third cloud',
        'Google Drive',
      ]);
      final row = find.byKey(const ValueKey('cloud-kind-fake-cloud'));
      expect(
        find.descendant(of: row, matching: find.text('Third hint')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.byIcon(KIcons.placeholder)),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField), 'third');
      await tester.pumpAndSettle();
      expect(find.text('Third cloud'), findsOneWidget);
      expect(find.text('WebDAV'), findsNothing);
      expect(find.text('Google Drive'), findsNothing);
    },
  );

  testWidgets('a tap on a registered source hands its kind over', (
    tester,
  ) async {
    final picked = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          extensionRegistryProvider.overrideWithValue(_withThirdSource()),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          pluginStreamingUnlockedProvider.overrideWithValue(false),
          cloudAccountsProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CloudRows(
              folded: '',
              empty: const SizedBox.shrink(),
              onPickKind: (kind) => picked.add(kind.name),
              onOpen: (_) {},
              onPin: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Third cloud'));
    expect(picked, ['fake-cloud']);
  });
  for (final count in [1, 2]) {
    testWidgets('$count unknown accounts have one entry, last', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius],
        preferred: audius.id,
        height: 1200,
        cloudAccounts: [
          _account('t-1', 'telegram', 'Chats'),
          if (count == 2) _account('d-1', 'discord', 'Server'),
        ],
        extraRoutes: [
          GoRoute(
            path: '/online/cloud/unsupported',
            builder: (_, _) => const Text('list'),
          ),
          GoRoute(
            path: '/online/cloud/:kind/accounts/:uid',
            builder: (_, s) => Text('page ${s.pathParameters['uid']}'),
          ),
        ],
      );
      await env.open(tester);
      await tester.tap(find.text('Đám mây'));
      await tester.pumpAndSettle();

      final row = find.byKey(const ValueKey('cloud-unsupported'));
      expect(
        find.descendant(of: row, matching: find.text('$count tài khoản')),
        findsOneWidget,
      );
      expect(rowOrder(tester, ['Tài khoản không hỗ trợ', 'OneDrive']), [
        'OneDrive',
        'Tài khoản không hỗ trợ',
      ]);
      final l10n = lookupAppLocalizations(const Locale('vi'));
      expect(
        find.textContaining(l10n.onlineSourcesCount(5), findRichText: true),
        findsOneWidget,
      );

      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(env.results, [SourcesSheetResult.navigated]);
      expect(find.text(count == 1 ? 'page t-1' : 'list'), findsOneWidget);
    });
  }

  testWidgets('no unknown account, no entry; a locked source is known', (
    tester,
  ) async {
    await pumpSheet(
      tester,
      sources: [audius],
      preferred: audius.id,
      height: 1200,
      registry: thirdCloudRegistry(
        scans: false,
        requiredFeature: const ProFeature('cloud'),
      ),
      cloudAccounts: [
        _account('s-1', 'subsonic', 'Home'),
        _account('f-1', 'fake-cloud', 'Locked'),
      ],
    );
    await tester.tap(find.text('open sheet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đám mây'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cloud-unsupported')), findsNothing);
    expect(find.byType(Divider), findsNothing);
  });

  testWidgets('the filter finds the entry by its title', (tester) async {
    await pumpSheet(
      tester,
      sources: [for (var i = 0; i < 6; i++) TestSource('id-$i', 'Plugin $i')],
      height: 1200,
      cloudAccounts: [_account('t-1', 'telegram', 'Chats')],
    );
    await tester.tap(find.text('open sheet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đám mây'));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('cloud-unsupported'));
    await tester.enterText(find.byType(TextField), 'khong ho tro');
    await tester.pumpAndSettle();
    expect(row, findsOneWidget);
    expect(find.text('WebDAV'), findsNothing);
    await tester.enterText(find.byType(TextField), 'webdav');
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    expect(find.text('WebDAV'), findsOneWidget);
  });
}

ExtensionRegistry _withThirdSource() => ExtensionRegistry()
  ..install(const [OnlineExtension()])
  ..addCloudSource(
    CloudSourceEntry(
      source: FakeCloudSource(FakeCloudServer()),
      name: (_) => 'Third cloud',
      shortName: (_) => 'Third',
      icon: KIcons.placeholder,
      hint: (_) => 'Third hint',
      emptyText: (_) => 'No account',
      accountPage: (_, {uid, prefill, setupPath}) => const SizedBox.shrink(),
    ),
  );
