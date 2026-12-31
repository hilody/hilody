import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/app_version.dart';

void main() {
  test('is the version of pubspec.yaml', () {
    expect(
      File('pubspec.yaml').readAsLinesSync(),
      contains('version: $appVersion'),
    );
  });
}
