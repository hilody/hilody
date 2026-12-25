import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('state of extensions never leaves the install in a backup', () {
    const rule = '<exclude domain="file" path="config/extensions"/>';
    String read(String name) =>
        File('android/app/src/main/res/xml/$name').readAsStringSync();
    String section(String xml, String tag) =>
        xml.split('<$tag>')[1].split('</$tag>').first;
    final extraction = read('data_extraction_rules.xml');

    expect(
      section(read('backup_rules.xml'), 'full-backup-content'),
      contains(rule),
    );
    expect(section(extraction, 'cloud-backup'), contains(rule));
    expect(section(extraction, 'device-transfer'), contains(rule));
  });
}
