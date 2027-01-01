import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/backup/state/backup_pending_provider.dart';
import 'package:hilody/src/foundation/domain/stored_data.dart';
import 'package:hilody/src/library/domain/info/unreadable_file.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/cover_storage_providers.dart';
import 'package:hilody/src/library/state/custom_cover_providers.dart';
import 'package:hilody/src/library/state/scan/display_volumes_provider.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/library/state/unreadable_files_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_storage_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/online/state/online_cover_providers.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/text/state/text_providers.dart';

class FakeData implements StoredData {
  FakeData(this.id, {this.bytes = 1024});
  @override
  final String id;
  int bytes;
  bool failSize = false;
  Completer<void>? gate;
  void Function()? onClear;
  int measured = 0;
  bool failClear = false;
  Completer<void>? clearGate;

  @override
  Future<int> sizeBytes() async {
    measured++;
    await gate?.future;
    if (failSize) throw StateError('unreadable');
    return bytes;
  }

  @override
  Future<void> clear() async {
    await clearGate?.future;
    if (failClear) throw StateError('clear failed');
    bytes = 0;
    onClear?.call();
  }
}

class AllData {
  final covers = FakeData('c', bytes: 0);
  final onlineCovers = FakeData('o', bytes: 0);
  final customCovers = FakeData('u', bytes: 0);
  final dictionaries = FakeData('x', bytes: 3 * 1024);
  bool hasDictionary = false;

  /// Lines of an imported file that wait.
  int pending = 0;
  final scan = StreamController<ScanStatus>.broadcast();
  bool extracting = false;
  List<UnreadableFile> unreadable = [];
  ScanProblems problems = noScanProblems;
  final waveforms = FakeData('w');
  final lyrics = FakeData('l');
  final translations = FakeData('t');
  final readings = FakeData('r');
  final logs = FakeData('p');

  /// Lyrics, translations, readings and 3 KB of library.
  final database = FakeData('d', bytes: 6 * 1024);

  List<int> get measured => [
    for (final d in [waveforms, lyrics, translations, readings, logs, database])
      d.measured,
  ];
}

/// What the Settings data page reads, faked: no disk, no database.
List<Override> dataPageOverrides(AllData all) => [
  extractedCoverStorageProvider.overrideWithValue(all.covers),
  onlineCoverStorageProvider.overrideWithValue(all.onlineCovers),
  customCoverStorageProvider.overrideWithValue(all.customCovers),
  hasDictionaryProvider.overrideWithValue(all.hasDictionary),
  dictionaryStorageProvider.overrideWithValue(all.dictionaries),
  scanStatusProvider.overrideWith((ref) => all.scan.stream),
  coverExtractingProvider.overrideWith((ref) => all.extracting),
  unreadableFilesProvider.overrideWith((ref) => Stream.value(all.unreadable)),
  scanProblemsProvider.overrideWith((ref) => all.problems),
  displayVolumesProvider.overrideWith(
    (ref) => Completer<StorageVolumes>().future,
  ),
  waveformStorageProvider.overrideWithValue(all.waveforms),
  onlineLyricsStorageProvider.overrideWithValue(all.lyrics),
  translationStorageProvider.overrideWithValue(all.translations),
  readingCacheProvider.overrideWithValue(all.readings),
  pluginLogStorageProvider.overrideWithValue(all.logs),
  databaseUsageProvider.overrideWithValue(all.database),
  backupPendingCountProvider.overrideWith((ref) => Stream.value(all.pending)),
];
