import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/cloud/cloud_address.dart';

void main() {
  test('cloud connection uses normalized synced URL', () {
    const source = Source(
      id: 1,
      uid: 'uid',
      kind: 'webdav',
      name: 'a',
      root: ' HTTPS://Example.COM:443/dav ',
      configJson: '{}',
      addedAt: 0,
      updatedAt: 0,
    );
    const mount = SourceMount(sourceId: 1, enabled: true, addedAt: 0);
    final url = cloudAddressOf(source, mount).uri;
    expect(url.origin, 'https://example.com');
    expect(url.pathSegments.first, 'dav');
    expect(
      () => normalizeCloudAddress('https://u:pw@example.com/'),
      throwsArgumentError,
    );
  });
}
