import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/plugins/domain/plugin_page_location.dart';

void main() {
  test('plain location has no query', () {
    expect(pluginPageLocation('id-1'), '/settings/plugins/p/id-1');
  });

  test('the install id is encoded once', () {
    expect(pluginPageLocation('p 1/x'), '/settings/plugins/p/p%201%2Fx');
  });

  test('a section adds the query', () {
    expect(
      pluginPageLocation('id-1', section: pluginPageConfigSection),
      '/settings/plugins/p/id-1?section=config',
    );
  });

  test('the location parses back to the same id and section', () {
    final uri = Uri.parse(pluginPageLocation('a b', section: 'config'));
    expect(uri.pathSegments.last, 'a b');
    expect(uri.queryParameters['section'], 'config');
  });
}
