import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../foundation/domain/stored_data.dart';
import '../../platform/state/platform_providers.dart';
import '../data/scan/extracted_cover_storage.dart';
import 'scan/scan_controller_provider.dart';

/// The covers taken from the music. Clearing them forgets the decoded
/// pictures and scans again.
final extractedCoverStorageProvider = Provider<StoredData>(
  (ref) => ExtractedCoverStorage(
    ref.watch(appPathsProvider).cacheDir.path,
    onCleared: () {},
  ),
);

/// Whether lost covers are being made again. A scan says so in its status;
/// this work does not.
final coverExtractingProvider = Provider<bool>((ref) {
  final flag = ref.watch(scanControllerProvider).extractingCovers;
  ref.onDispose(() => flag.removeListener(ref.invalidateSelf));
  return flag.value;
});
