import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';

import '../../database/support/test_db.dart';
import '../../support/fake_document_picker.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
import '../data/services_test_support.dart';

/// A container over an in-memory database; [unlocked] is the Pro state.
class StateHarness {
  StateHarness({
    bool unlocked = false,
    List<Override> more = const [],
    FetchAnswer? fetch,
  }) {
    db = openTestDb();
    dir = tempDir();
    container = ProviderContainer(
      overrides: [
        deviceIdProvider.overrideWithValue('test-device'),
        settingsStoreProvider.overrideWithValue(settings),
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(TestAppPaths.single(dir)),
        documentPickerProvider.overrideWithValue(
          FakeDocumentPicker()
            ..onRead = (_, _) async => throw StateError('unused'),
        ),
        scriptCheckerProvider.overrideWithValue(FakeChecker()),
        pluginFetcherProvider.overrideWithValue(
          FakeFetcher(fetch ?? (_) async => throw StateError('offline')),
        ),
        pluginStreamingUnlockedProvider.overrideWithValue(unlocked),
        ...more,
      ],
    );
  }

  /// Lets the first scan of the package folders end. A test that writes rows
  /// without folders calls it first: the app has scanned long before such a
  /// row exists, and a scan that began after it would list it as missing.
  Future<void> started() async {
    await container.read(pluginServicesProvider).queue.startup;
  }

  /// The settings the providers read (the streaming slot preference).
  final settings = MemorySettingsStore();
  late final AppDatabase db;
  late final Directory dir;
  late final ProviderContainer container;

  /// Reads [provider] after the streams behind it delivered (a few turns of
  /// the event loop).
  Future<T> settled<T>(ProviderListenable<T> provider) async {
    final sub = container.listen(provider, (_, _) {});
    addListener(sub);
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    return sub.read();
  }

  final _subs = <ProviderSubscription<Object?>>[];
  void addListener(ProviderSubscription<Object?> sub) => _subs.add(sub);

  Future<void> dispose() async {
    for (final s in _subs) {
      s.close();
    }
    container.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  }
}
