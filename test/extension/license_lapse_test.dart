import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart'
    show
        ExtensionRegistry,
        LicenseLapse,
        LicenseService,
        LicenseStatus,
        ProFeature;
import 'package:hilody/src/extension/state/extension_providers.dart';

import '../support/fake_cloud_source.dart';

const _feature = ProFeature('test.cloud');

class _Lapsing implements LicenseService, LicenseLapse {
  final _changes = StreamController<void>.broadcast();
  bool granted = false;
  bool isLapsed = true;

  void changed() => _changes.add(null);

  @override
  LicenseStatus statusOf(ProFeature feature) =>
      granted ? LicenseStatus.granted : LicenseStatus.locked;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  bool lapsed(ProFeature feature) => feature == _feature && isLapsed;
}

ProviderContainer _container(LicenseService license) {
  final registry = ExtensionRegistry()
    ..addCloudSource(
      fakeCloudEntry(FakeCloudServer(), requiredFeature: _feature),
    )
    ..setLicenseService(license);
  final container = ProviderContainer(
    overrides: [extensionRegistryProvider.overrideWithValue(registry)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('an extension can add the lapse answer to its license service', () {
    final LicenseService service = _Lapsing();
    expect(service, isA<LicenseLapse>());
  });

  test('the lapse of a source kind follows the license', () async {
    final license = _Lapsing();
    final container = _container(license);
    final seen = <bool>[];
    container.listen(
      cloudSourceLapsedProvider('fake-cloud'),
      (_, lapsed) => seen.add(lapsed),
      fireImmediately: true,
    );
    Future<void> change() async {
      license.changed();
      await pumpEventQueue();
    }

    expect(seen, [true]);
    // Revoked: still locked, no longer a lapse.
    license.isLapsed = false;
    await change();
    expect(seen, [true, false]);
    license.isLapsed = true;
    await change();
    expect(seen, [true, false, true]);
    // Renewed: not blocked at all.
    license.granted = true;
    await change();
    expect(seen.last, isFalse);
  });

  test('a kind that is not registered has not lapsed', () {
    final container = _container(_Lapsing());
    expect(container.read(cloudSourceLapsedProvider('other')), isFalse);
  });
}
