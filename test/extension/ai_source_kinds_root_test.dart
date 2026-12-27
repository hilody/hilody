import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/hilody_bootstrap.dart';
import 'package:hilody/src/fonts/data/font_registrar.dart';
import 'package:hilody/src/library/state/track_search_provider.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../database/support/test_db.dart';
import '../support/memory_settings_store.dart';
import '../support/test_app_paths.dart';

class _Source implements CloudSource {
  _Source(this.kind);
  @override
  final String kind;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CloudSourceEntry _entry(String kind, {required bool sharesWithAi}) =>
    CloudSourceEntry(
      source: _Source(kind),
      name: (_) => kind,
      shortName: (_) => kind,
      icon: KIcons.placeholder,
      hint: (_) => kind,
      emptyText: (_) => kind,
      accountPage: (_, {uid, prefill, setupPath}) => const SizedBox(),
      sharesWithAi: sharesWithAi,
    );

void main() {
  testWidgets('the app root keeps from the AI what a source does not share', (
    tester,
  ) async {
    final db = openTestDb();
    addTearDown(() => tester.runAsync(db.close));
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('ai-kinds-'),
    );
    addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));
    final registry = ExtensionRegistry()
      ..addCloudSource(_entry('shares', sharesWithAi: true))
      ..addCloudSource(_entry('keeps', sharesWithAi: false));
    late WidgetRef capturedRef;

    await tester.pumpWidget(
      buildHilodyRoot(
        started: BootstrapResult(
          nativeVersions: 'test',
          paths: TestAppPaths.single(dir!),
          settings: MemorySettingsStore(),
          deviceId: 'test-device',
          database: db,
          registry: registry,
        ),
        fontRegistrar: FontRegistrar(),
        resolveWindowMode: () async => false,
        edgeToEdge: false,
        child: Consumer(
          builder: (_, ref, _) {
            capturedRef = ref;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    try {
      await tester.pump();
      expect(capturedRef.read(aiSourceKindsProvider), {
        'local',
        'plugin',
        'shares',
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(pumpEventQueue);
      await tester.pump(const Duration(milliseconds: 1));
    }
  });
}
