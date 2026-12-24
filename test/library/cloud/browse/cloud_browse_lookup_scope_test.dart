import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_lookup.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';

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
      await tester.runAsync(() async {
        final db = openTestDb();
        final limiter = HostLimiter();
        final container = ProviderContainer(
          retry: (_, _) => null,
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            extensionRegistryProvider.overrideWithValue(
              ExtensionRegistry()..install(const [OnlineExtension()]),
            ),
            cloudServicesOverride(
              limiter: limiter,
              metered: () => false,
              decode: (path, _) async => TagRead(path: path),
              saveCover: (_) async => 'cover',
            ),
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
            .insert(
              SourceMountsCompanion.insert(sourceId: Value(id), addedAt: 0),
            );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const SizedBox(),
          ),
        );
        final lookup = container.read(cloudBrowseLookupProvider);
        adapters.add(await lookup('uid', CancelToken()));
        adapters.addAll(
          await Future.wait([
            for (var i = 0; i < 2; i++) lookup('uid', CancelToken()),
          ]),
        );
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        await limiter.dispose();
        await db.close();
      });
      expect(adapters, [isAdapter, isAdapter, isAdapter]);
    });
  }
}
