import 'dart:async';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../foundation/domain/stored_data.dart';
import '../../platform/state/platform_providers.dart';
import '../data/scan/extracted_cover_storage.dart';
import 'scan/scan_controller_provider.dart';
import 'scan_providers.dart';

/// The covers taken from the music. Clearing them forgets the decoded
/// pictures and scans again.
final extractedCoverStorageProvider = Provider<StoredData>(
  (ref) => ExtractedCoverStorage(
    ref.watch(appPathsProvider).cacheDir.path,
    onCleared: () {
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      unawaited(ref.read(libraryScanCommandsProvider).rescan());
    },
  ),
);

/// Whether lost covers are being made again. A scan says so in its status;
/// this work does not.
final coverExtractingProvider = Provider<bool>((ref) {
  final flag = ref.watch(scanControllerProvider).extractingCovers;
  flag.addListener(ref.invalidateSelf);
  ref.onDispose(() => flag.removeListener(ref.invalidateSelf));
  return flag.value;
});
