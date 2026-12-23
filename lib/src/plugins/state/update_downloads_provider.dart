import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../foundation/async/download_progress.dart';
import '../data/install/update_downloads.dart';

/// The running in-place updates of plugins and skins; screens cancel here.
final updateDownloadsProvider = Provider<UpdateDownloads>((ref) {
  final downloads = UpdateDownloads();
  ref.onDispose(downloads.dispose);
  return downloads;
});

/// What each running update is doing, by install id.
final updateProgressProvider = StreamProvider<Map<String, DownloadProgress>>(
  (ref) => ref.watch(updateDownloadsProvider).watch(),
);
