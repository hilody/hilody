import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shared stream proxy is independent of plugin and online libraries', () {
    final root = Directory('lib/src/playback/data/stream_proxy');
    final directives = RegExp(
      r'''\b(?:import|export|part)\s+[^;]*(?:plugins|online)/[^;]*;''',
    );
    final files = root
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    expect(files, isNotEmpty);
    for (final file in files) {
      expect(
        directives.firstMatch(file.readAsStringSync())?.group(0),
        isNull,
        reason: file.path,
      );
    }
  });
}
