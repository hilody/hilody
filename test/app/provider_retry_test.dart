import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/hilody_bootstrap.dart';
import 'package:hilody/src/fonts/data/font_registrar.dart';

import '../database/support/test_db.dart';
import '../support/memory_settings_store.dart';
import '../support/test_app_paths.dart';

void main() {
  testWidgets('the app root retries no failed provider by itself', (
    tester,
  ) async {
    final db = openTestDb();
    addTearDown(() => tester.runAsync(db.close));
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('provider-retry-'),
    );
    addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));
    final root = buildHilodyRoot(
      started: BootstrapResult(
        nativeVersions: 'test',
        paths: TestAppPaths.single(dir!),
        settings: MemorySettingsStore(),
        deviceId: 'test-device',
        database: db,
        registry: ExtensionRegistry(),
      ),
      fontRegistrar: FontRegistrar(),
      resolveWindowMode: () async => false,
      edgeToEdge: false,
      child: const SizedBox.shrink(),
    );
    final scope = root as ProviderScope;
    expect(scope.retry!(0, Exception('x')), isNull);
  });
}
