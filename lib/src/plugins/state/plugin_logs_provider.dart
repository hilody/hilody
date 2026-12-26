import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/logs/run_log_event.dart';
import 'plugin_actions_provider.dart';

// Screens read the log entry type through this file, never from `domain/`.
export '../domain/logs/run_log_event.dart' show RunLogEvent, RunLogRequest;

export '../data/logs/plugin_log_reader.dart' show logIsolateThresholdBytes;

/// What the log page lists: the entries (newest first) and which ones to keep.
typedef PluginLogQuery = ({String installId, bool errorsOnly});

/// The entries of one plugin's log, newest first, at most 500, none older
/// than the log's age limit. With `errorsOnly` only failed runs.
final pluginLogEntriesProvider = FutureProvider.autoDispose
    .family<List<RunLogEvent>, PluginLogQuery>(
      (ref, query) => ref
          .watch(pluginLogReaderProvider)
          .readLog(query.installId, errorsOnly: query.errorsOnly),
    );

/// "N lỗi hôm nay · M mục" of the plugin page: failures of today (local
/// date) and all entries kept.
typedef PluginLogSummary = ({int errorsToday, int total});

final pluginLogSummaryProvider = FutureProvider.autoDispose
    .family<PluginLogSummary, String>((ref, installId) async {
      final all = await ref.watch(
        pluginLogEntriesProvider((installId: installId, errorsOnly: false))
            .future,
      );
      final now = DateTime.now();
      final errorsToday = all
          .where(
            (e) =>
                e.isFailure &&
                e.time.toLocal().year == now.year &&
                e.time.toLocal().month == now.month &&
                e.time.toLocal().day == now.day,
          )
          .length;
      return (errorsToday: errorsToday, total: all.length);
    });

/// The folder that holds the log files ("Mở thư mục log").
final pluginLogFolderProvider = Provider<Directory>(
  (ref) => ref.watch(pluginLogReaderProvider).logFolder,
);

/// Deletes the log of [installId] and refreshes what the screens show.
final pluginLogOpsProvider = Provider<PluginLogOps>(PluginLogOps._);

/// "Xoá nhật ký".
class PluginLogOps {
  PluginLogOps._(this._ref);

  final Ref _ref;

  Future<void> clear(String installId) async {
    await _ref.read(pluginLogReaderProvider).clearLog(installId);
    _ref.invalidate(pluginLogEntriesProvider);
    _ref.invalidate(pluginLogSummaryProvider(installId));
  }
}
