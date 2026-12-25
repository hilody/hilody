import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/screens/plugins/plugin_paths.dart';

void main() {
  test('a plugin page and its log encode the install id', () {
    expect(PluginPaths.plugin('p 1/x'), '/settings/plugins/p/p%201%2Fx');
    expect(PluginPaths.pluginLogs('a'), '/settings/plugins/p/a/logs');
  });
}
