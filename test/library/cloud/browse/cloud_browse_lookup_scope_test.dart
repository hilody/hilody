import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_result.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_lookup.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_services.dart';
import 'package:hilody/src/library/state/cloud/browse/viewed_cloud_account.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/platform/data/network_cost/network_cost_unsupported.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_source_api/testing.dart';

import '../../../support/browse_lookup.dart';
import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';

void main() {
  // Under a ProviderScope an unused provider is disposed in a microtask, sooner
  // than in a bare container: the storage is given back before its adapter is
  // asked for.
  for (final (kind, isAdapter) in [
    ('subsonic', isA<LibraryCloudBrowse>()),
    ('webdav', isA<FolderCloudBrowse>()),
  ]) {
    testWidgets('a $kind account has its browse adapter in the app', (
      tester,
    ) async {
      final adapters = <Object?>[];
      await _withAccount(tester, kind, (container) async {
        final lookup = container.read(cloudBrowseLookupProvider);
        adapters.add(await lookup('uid', CancelToken(), (a) async => a));
        adapters.addAll(
          await Future.wait([
            for (var i = 0; i < 2; i++)
              lookup('uid', CancelToken(), (a) async => a),
          ]),
        );
      });
      expect(adapters, [isAdapter, isAdapter, isAdapter]);
    });
  }

  testWidgets('the viewed account is freed when nobody reads it', (
    tester,
  ) async {
    final uids = <String?>[];
    bool? keptAfterClose;
    await _withAccount(tester, 'webdav', (container) async {
      await _accounts(container);
      final provider = viewedCloudAccountUidProvider('webdav');
      final account = viewedCloudAccountProvider('webdav');
      final listener = container.listen(account, (_, _) {});
      uids.add(listener.read()?.uid);
      listener.close();
      await pumpEventQueue();
      keptAfterClose =
          container.read(provider.exists) || container.read(account.exists);
      uids.add(container.read(provider));
    });
    expect(keptAfterClose, isFalse);
    expect(uids, ['uid', 'uid']);
  });

  testWidgets('the browse runner keeps the viewed account', (tester) async {
    bool? kept;
    String? viewed;
    await _withAccount(tester, 'webdav', (container) async {
      await _accounts(container);
      final runner = container.read(accountBrowseRunnerProvider('webdav'));
      await pumpEventQueue();
      kept = container.read(viewedCloudAccountUidProvider('webdav').exists);
      viewed = runner.viewedUid;
    });
    expect(kept, isTrue);
    expect(viewed, 'uid');
  });

  testWidgets('a browse service keeps its pages while nobody reads it', (
    tester,
  ) async {
    var calls = 0;
    final browse = FakeCloudBrowse(
      onAlbums: (_, _) async {
        calls++;
        return const Ok(BrowsePage<CloudAlbumCard>(items: []));
      },
    );
    final results = <Object>[];
    await _withAccount(
      tester,
      'subsonic',
      overrides: [
        cloudBrowseLookupProvider.overrideWithValue(
          browseLookup((_, _) async => browse),
        ),
      ],
      (container) async {
        await _accounts(container);
        for (var i = 0; i < 2; i++) {
          final service = container.read(
            libraryBrowseServiceProvider('subsonic'),
          );
          results.add(await service.albums('uid', cancel: CancelToken()));
          await pumpEventQueue();
        }
      },
    );
    expect(results, everyElement(isA<BrowseItems<Object?>>()));
    expect(results, hasLength(2));
    expect(calls, 1);
  });
}

/// Runs [body] under a [ProviderScope] container with one [kind] account.
Future<void> _withAccount(
  WidgetTester tester,
  String kind,
  Future<void> Function(ProviderContainer container) body, {
  List<Override> overrides = const [],
}) => tester.runAsync(() async {
  final db = openTestDb();
  final limiter = HostLimiter();
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      networkCostProvider.overrideWithValue(const UnsupportedNetworkCost()),
      extensionRegistryProvider.overrideWithValue(
        ExtensionRegistry()..install(const [OnlineExtension()]),
      ),
      cloudServicesOverride(
        limiter: limiter,
        metered: () => false,
        decode: (path, _) async => TagRead(path: path),
        saveCover: (_) async => 'cover',
      ),
      ...overrides,
    ],
  );
  final id = await db
      .into(db.sources)
      .insert(
        SourcesCompanion.insert(
          uid: 'uid',
          kind: kind,
          name: 'server',
          account: const Value('u'),
          root: const Value('http://a.example'),
          configJson: const Value('{"auth":{"password":"p"}}'),
          addedAt: 0,
          updatedAt: 0,
        ),
      );
  await db
      .into(db.sourceMounts)
      .insert(SourceMountsCompanion.insert(sourceId: Value(id), addedAt: 0));
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const SizedBox()),
  );
  await body(container);
  await tester.pumpWidget(const SizedBox());
  container.dispose();
  await limiter.dispose();
  await db.close();
});

/// A provider without a listener is paused, so its stream needs one.
Future<void> _accounts(ProviderContainer container) async {
  container.listen(cloudAccountsProvider, (_, _) {});
  await container.read(cloudAccountsProvider.future);
}
