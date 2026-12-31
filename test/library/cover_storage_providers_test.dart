import 'dart:async';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/scan/scan_pipeline_types.dart';
import 'package:hilody/src/library/state/cover_storage_providers.dart';
import 'package:hilody/src/library/state/scan/scan_controller.dart';
import 'package:hilody/src/library/state/scan/scan_controller_provider.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';

import '../support/fake_scan_commands.dart';
import '../support/test_app_paths.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> clearing(FakeScanCommands commands) async {
    final root = Directory.systemTemp.createTempSync('hilody_covers');
    addTearDown(() => root.deleteSync(recursive: true));
    final container = ProviderContainer(
      overrides: [
        appPathsProvider.overrideWithValue(TestAppPaths.under(root)),
        libraryScanCommandsProvider.overrideWithValue(commands),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('clearing the covers from the music scans again', () async {
    final commands = FakeScanCommands();
    final container = await clearing(commands);
    await container.read(extractedCoverStorageProvider).clear();
    expect(commands.rescans, 1);
  });

  test('clearing them forgets the decoded pictures', () async {
    final container = await clearing(FakeScanCommands());
    final images = PaintingBinding.instance.imageCache;
    images.putIfAbsent(
      'cover',
      () => OneFrameImageStreamCompleter(Completer<ImageInfo>().future),
    );
    expect(images.containsKey('cover'), isTrue);
    await container.read(extractedCoverStorageProvider).clear();
    expect(images.containsKey('cover'), isFalse);
  });

  test('covers being made again are followed as they change', () async {
    final controller = ScanController(
      runPass: (_, _, {required full}) async => ScanOutcome(),
      runCoverMisses: (_, _, _) async => ScanOutcome(),
      isSetupDone: () => true,
      collectGarbage: () async {},
      collectCoverFiles: () async {},
    );
    addTearDown(controller.dispose);
    final container = ProviderContainer(
      overrides: [scanControllerProvider.overrideWithValue(controller)],
    );
    addTearDown(container.dispose);
    container.listen(coverExtractingProvider, (_, _) {});
    expect(container.read(coverExtractingProvider), isFalse);
    controller.extractingCovers.value = true;
    await container.pump();
    expect(container.read(coverExtractingProvider), isTrue);
    controller.extractingCovers.value = false;
    await container.pump();
    expect(container.read(coverExtractingProvider), isFalse);
  });
}
