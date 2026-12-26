import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();

  test('the background task service is private and of type dataSync', () {
    final service = RegExp(r'<service\b[^>]*?>')
        .allMatches(manifest)
        .map((m) => m[0]!)
        .singleWhere((tag) => tag.contains('".BackgroundTaskService"'));

    expect(service, contains('android:exported="false"'));
    expect(service, contains('android:foregroundServiceType="dataSync"'));
    // Self-closing: no intent filter.
    expect(service, endsWith('/>'));
  });

  test('declares what the service and its notice need', () {
    for (final name in [
      'FOREGROUND_SERVICE',
      'FOREGROUND_SERVICE_DATA_SYNC',
      'POST_NOTIFICATIONS',
      'WAKE_LOCK',
    ]) {
      expect(
        manifest,
        contains('<uses-permission android:name="android.permission.$name"/>'),
      );
    }
  });
}
