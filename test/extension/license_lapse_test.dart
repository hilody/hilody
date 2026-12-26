import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart'
    show LicenseLapse, LicenseService, LicenseStatus, ProFeature;

class _Lapsing implements LicenseService, LicenseLapse {
  @override
  LicenseStatus statusOf(ProFeature feature) => LicenseStatus.locked;

  @override
  Stream<void> get changes => const Stream<void>.empty();

  @override
  bool lapsed(ProFeature feature) => true;
}

void main() {
  test('an extension can add the lapse answer to its license service', () {
    final LicenseService service = _Lapsing();
    expect(service, isA<LicenseLapse>());
  });
}
