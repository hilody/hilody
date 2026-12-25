import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/online/state/source/cloud_kind_setting.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/cloud_kinds.dart';
import '../../../support/fake_cloud_source.dart';
import '../../../support/memory_settings_store.dart';

class _Telegram extends FakeCloudSource {
  _Telegram() : super(FakeCloudServer());

  @override
  String get kind => 'telegram';
}

final _telegram = CloudSourceEntry(
  source: _Telegram(),
  name: (_) => 'Telegram',
  shortName: (_) => 'Telegram',
  icon: KIcons.placeholder,
  hint: (_) => '',
  emptyText: (_) => '',
  accountPage: (_, {uid, prefill, setupPath}) => const SizedBox.shrink(),
);

Future<MemorySettingsStore> _store(Object? kind) async {
  final settings = MemorySettingsStore();
  if (kind != null) await settings.write('online.cloudKind', kind);
  return settings;
}

ProviderContainer _container(
  MemorySettingsStore settings, [
  ExtensionRegistry? registry,
]) => ProviderContainer.test(
  overrides: [
    settingsStoreProvider.overrideWithValue(settings),
    if (registry != null) extensionRegistryProvider.overrideWithValue(registry),
  ],
);

void main() {
  test('a stored kind without a source shows nothing and stays', () async {
    final settings = await _store('telegram');

    final without = _container(settings, testCloudRegistry);
    expect(without.read(activeCloudSourceProvider), isNull);
    expect(settings.read('online.cloudKind'), 'telegram');

    final registered = _container(
      settings,
      ExtensionRegistry()..addCloudSource(_telegram),
    );
    expect(registered.read(activeCloudSourceProvider), same(_telegram));
  });

  test('a stored number reads as no kind', () async {
    final container = _container(await _store(7));
    expect(container.read(cloudKindSettingProvider), isNull);
    expect(container.read(activeCloudSourceProvider), isNull);
  });

  // Without an override the registry throws, so reading it would fail.
  test('nothing stored asks for no registry', () async {
    final container = _container(await _store(null));
    expect(container.read(activeCloudSourceProvider), isNull);
  });
}
