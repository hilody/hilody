import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/background_task.dart';

void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();

  test(
    'the background task service is private and has the types of its work',
    () {
      final service = RegExp(r'<service\b[^>]*?>')
          .allMatches(manifest)
          .map((m) => m[0]!)
          .singleWhere((tag) => tag.contains('".BackgroundTaskService"'));

      expect(service, contains('android:exported="false"'));
      expect(
        service,
        contains('android:foregroundServiceType="dataSync|connectedDevice"'),
      );
      // Self-closing: no intent filter.
      expect(service, endsWith('/>'));
    },
  );

  test('the native side knows every kind of work', () {
    final kotlin = File(
      'android/app/src/main/kotlin/io/github/hilody/hilody/'
      'BackgroundTaskChannel.kt',
    ).readAsStringSync();
    for (final work in BackgroundWork.values) {
      expect(kotlin, contains('${work.name.toUpperCase()}("${work.name}", '));
    }
  });

  test('declares what the service and its notice need', () {
    for (final name in [
      'FOREGROUND_SERVICE',
      'FOREGROUND_SERVICE_DATA_SYNC',
      'FOREGROUND_SERVICE_CONNECTED_DEVICE',
      'CHANGE_NETWORK_STATE',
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
