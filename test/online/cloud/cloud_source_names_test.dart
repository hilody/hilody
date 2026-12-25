import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The only places that may name a source of the app: where it is written,
/// where it is registered, and the stored values of the database.
bool _mayName(String path) =>
    path.startsWith('lib/src/storage/') ||
    path == 'lib/src/online/online_extension.dart' ||
    path.startsWith('lib/src/database/tables/');

final _names = [
  RegExp(r'\bSourceKind\.(subsonic|webdav)\b'),
  RegExp('[\'"](subsonic|webdav)[\'"]'),
  RegExp(r'\b(Subsonic|WebDav)(Provider|Client|Source)\b'),
  RegExp(r'''import\s+['"][^'"]*storage/data/(subsonic|webdav)'''),
];

/// What a source written outside the app may import.
final _allowed = RegExp(
  r'^(dart:|package:(flutter|flutter_riverpod|material_ui|hilody_ui|'
  r'hilody_source_api)/|package:hilody/hilody\.dart$|'
  r'fake_cloud_(source|account_page)\.dart$)',
);

void main() {
  test('no file of the app names a cloud source', () {
    final files = Directory('lib/src')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files.length, greaterThan(500), reason: 'wrong folder');
    final found = <String>[];
    for (final file in files) {
      if (_mayName(file.path)) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (_names.any((p) => p.hasMatch(lines[i]))) {
          found.add('${file.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(found, isEmpty, reason: found.join('\n'));
  });

  test('the fake sources use only what an extension has', () {
    final found = <String>[];
    for (final path in [
      'test/support/fake_cloud_source.dart',
      'test/support/fake_cloud_account_page.dart',
    ]) {
      final text = File(path).readAsStringSync();
      for (final match in RegExp(
        r'''^(?:import|export)\s+['"]([^'"]+)['"]''',
        multiLine: true,
      ).allMatches(text)) {
        final target = match.group(1)!;
        if (_allowed.hasMatch(target)) continue;
        final line = '\n'.allMatches(text.substring(0, match.start)).length + 1;
        found.add('$path:$line: $target');
      }
    }
    expect(found, isEmpty, reason: found.join('\n'));
  });
}
