import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (what, rule) in [
    (
      'state of extensions',
      '<exclude domain="file" path="config/extensions"/>',
    ),
    (
      'the note that notices were asked for',
      '<exclude domain="sharedpref" path="background_task.xml"/>',
    ),
  ]) {
    test('$what never leaves the install in a backup', () {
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
}
