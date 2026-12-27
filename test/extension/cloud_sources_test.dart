import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/state/track_search_provider.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

class _Source implements CloudSource {
  _Source(this.kind);
  @override
  final String kind;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _License implements LicenseService {
  var status = LicenseStatus.locked;
  final controller = StreamController<void>.broadcast(sync: true);
  @override
  LicenseStatus statusOf(ProFeature feature) => status;
  @override
  Stream<void> get changes => controller.stream;
}

CloudSourceEntry _entry(
  String kind, {
  ProFeature? feature,
  bool sharesWithAi = true,
}) => CloudSourceEntry(
  source: _Source(kind),
  name: (_) => kind,
  shortName: (_) => kind,
  icon: KIcons.placeholder,
  hint: (_) => kind,
  emptyText: (_) => kind,
  accountPage: (_, {uid, prefill, setupPath}) => const SizedBox(),
  requiredFeature: feature,
  sharesWithAi: sharesWithAi,
);

void main() {
  test('AI may read local, plugin and sharing cloud sources only', () {
    expect(_entry('a').sharesWithAi, isTrue);
    expect(aiSourceKinds([_entry('a'), _entry('b', sharesWithAi: false)]), {
      'local',
      'plugin',
      'a',
    });
  });

  test('sources keep registration order', () {
    final registry = ExtensionRegistry()
      ..addCloudSource(_entry('b'))
      ..addCloudSource(_entry('a'));
    expect(registry.cloudSources.map((e) => e.source.kind), ['b', 'a']);
    expect(registry.cloudSource('a')?.source.kind, 'a');
    expect(registry.cloudSource('other'), isNull);
  });

  test('a repeated or reserved kind throws', () {
    final registry = ExtensionRegistry()..addCloudSource(_entry('a'));
    for (final kind in ['a', 'local', 'plugin']) {
      expect(
        () => registry.addCloudSource(_entry(kind)),
        throwsStateError,
        reason: kind,
      );
    }
  });

  test('a source is blocked until registered and licensed', () async {
    final license = _License();
    addTearDown(license.controller.close);
    final container = ProviderContainer(
      overrides: [
        extensionRegistryProvider.overrideWithValue(
          ExtensionRegistry()
            ..addCloudSource(_entry('free'))
            ..addCloudSource(_entry('pro', feature: const ProFeature('pro'))),
        ),
        licenseServiceProvider.overrideWithValue(license),
      ],
    );
    addTearDown(container.dispose);
    expect(
      container.read(cloudSourceBlockProvider('other')),
      CloudSourceBlock.notRegistered,
    );
    expect(container.read(cloudSourceBlockProvider('free')), isNull);

    final seen = <CloudSourceBlock?>[];
    container.listen(
      cloudSourceBlockProvider('pro'),
      (_, next) => seen.add(next),
      fireImmediately: true,
    );
    for (final status in [LicenseStatus.granted, LicenseStatus.locked]) {
      license.status = status;
      license.controller.add(null);
      await container.pump();
    }
    expect(seen, [CloudSourceBlock.locked, null, CloudSourceBlock.locked]);
  });
}
