import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/state/online/streaming_lyrics_sources_provider.dart';
import 'package:hilody/src/platform/domain/file_manager.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/plugins/domain/logs/run_log_event.dart';
import 'package:hilody/src/plugins/data/run/plugin_pauses.dart';
import 'package:hilody/src/plugins/state/plugin_logs_provider.dart';
import 'package:hilody/src/plugins/state/plugin_run_info_provider.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';

/// Deletes of the Dữ liệu block, recorded; [fail] makes them throw.
class FakeDataOps implements PluginDataOps {
  final storageCleared = <String>[];
  final lyricsCleared = <String>[];
  bool fail = false;

  /// Holds every delete back until it is completed.
  Completer<void>? gate;

  @override
  Future<void> clearStorage(String installId) async {
    await gate?.future;
    if (fail) throw StateError('disk');
    storageCleared.add(installId);
  }

  @override
  Future<void> clearSavedLyrics(String providerId) async {
    await gate?.future;
    if (fail) throw StateError('disk');
    lyricsCleared.add(providerId);
  }
}

/// A file manager that records what it was asked to show.
class FakeFileManager implements FileManager {
  FakeFileManager({this.canReveal = true});

  final revealed = <String>[];
  bool fails = false;

  @override
  final bool canReveal;

  @override
  bool get canTrash => true;

  @override
  Future<Result<void, FileManagerError>> reveal(String absolutePath) async {
    revealed.add(absolutePath);
    return fails ? const Err(FileManagerError.failed) : const Ok(null);
  }
}

/// What a plugin's run side shows on its page and log page.
class RunState {
  RunState({
    this.storageBytes = 0,
    this.savedLyrics = SavedLyricsStats.none,
    this.sizesFail = false,
    this.errorsToday = 0,
    this.entries = const [],
    this.pausedUntil,
    this.pauses,
    this.summaryOf,
    FakeDataOps? ops,
    FakeFileManager? files,
  }) : ops = ops ?? FakeDataOps(),
       files = files ?? FakeFileManager();

  final int storageBytes;
  final SavedLyricsStats savedLyrics;

  /// Reading what is kept fails.
  final bool sizesFail;
  final int errorsToday;
  final List<RunLogEvent> entries;
  final DateTime? pausedUntil;

  /// Real pauses (a test that lets one end); [pausedUntil] is then unused.
  final PluginPauses? pauses;

  /// Replaces the fixed log summary (to count reads).
  final Future<PluginLogSummary> Function(String installId)? summaryOf;
  final FakeDataOps ops;
  final FakeFileManager files;

  List<Override> get overrides => [
    pluginDataOpsProvider.overrideWithValue(ops),
    fileManagerProvider.overrideWithValue(files),
    pluginStorageBytesProvider.overrideWith(
      (ref, id) async => sizesFail ? throw StateError('read') : storageBytes,
    ),
    savedLyricsStatsProvider.overrideWith(
      (ref, id) async => sizesFail ? throw StateError('read') : savedLyrics,
    ),
    pluginLogSummaryProvider.overrideWith(
      (ref, id) =>
          summaryOf?.call(id) ??
          Future.value((errorsToday: errorsToday, total: entries.length)),
    ),
    pluginLogEntriesProvider.overrideWith(
      (ref, q) async => q.errorsOnly
          ? [
              for (final e in entries)
                if (e.isFailure) e,
            ]
          : entries,
    ),
    pluginLogFolderProvider.overrideWithValue(Directory('/data/plugin-logs')),
    if (pauses != null)
      pluginPausesProvider.overrideWithValue(pauses!)
    else
      pluginPauseProvider.overrideWith((ref, id) => pausedUntil),
    lyricsSourcesProvider.overrideWithValue(const []),
    streamingLyricsSourcesProvider.overrideWithValue(const {}),
  ];
}

/// An entry of the log, [ago] before now.
RunLogEvent logEvent({
  Duration ago = Duration.zero,
  String script = 'lyrics.search',
  String kind = runLogKindOk,
  String? message,
  List<String> console = const [],
  Object? query,
}) => RunLogEvent(
  time: DateTime.now().subtract(ago),
  installId: 'id-demo',
  pluginName: 'Demo',
  version: '3',
  script: script,
  kind: kind,
  message: message,
  console: console,
  query: query,
);
