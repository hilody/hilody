import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../media/domain/remote_sources.dart';
import '../data/store/plugin_row_types.dart';
import '../domain/install/free_rule.dart';
import 'plugin_actions_provider.dart';
import 'plugin_store_providers.dart';
import 'streaming_slot_preference.dart';

final _log = Logger('remote_sources');

/// Every streaming plugin row, live or removed. Tests override it.
final streamingPluginRowsProvider = StreamProvider<List<StreamingPluginRow>>(
  (ref) => ref
      .watch(pluginRowsProvider)
      .watchStreaming()
      .transform(
        StreamTransformer<
          List<StreamingPluginRow>,
          List<StreamingPluginRow>
        >.fromHandlers(
          handleError: (error, stack, sink) {
            _log.warning(
              'Reading streaming plugins failed: ${error.runtimeType}',
            );
            sink.addError(error, stack);
          },
        ),
      ),
);

/// Keeps the rows and the activity arriving for the life of the container.
/// A provider with no listener pauses, and a paused stream stops, so a plain
/// `read` of [remoteSourcesProvider] would see an old answer; these two
/// listeners are closed with the container.
final _liveInputsProvider = Provider<void>((ref) {
  final rows = ref.container.listen(streamingPluginRowsProvider, (_, _) {});
  final activity = ref.container.listen(pluginActivityProvider, (_, _) {});
  ref.onDispose(() {
    rows.close();
    activity.close();
  });
});

/// Whether the source of an online song can play it now (see
/// [RemoteSources]). Immutable value; callers `select` the one answer they
/// need. Once anything has read this provider, its inputs stay live until the
/// container is disposed, so later one-time reads are current. The very first
/// read is [RemoteSources.unknown] until the rows arrive: a one-time caller
/// must read or listen at its own construction, earlier than it needs the
/// answer. Also `unknown` when the rows failed before the first value; a
/// later read error keeps the last value. The lock comes from
/// `lockedStreamingIds` with the inputs of the store list; while the activity
/// (the missing folders) has no value nothing is locked.
final remoteSourcesProvider = Provider<RemoteSources>((ref) {
  ref.watch(_liveInputsProvider);
  final rows = ref.watch(streamingPluginRowsProvider).value;
  // Null until the activity has a value.
  final missing = ref.watch(
    pluginActivityProvider.select((a) => a.value?.missing),
  );
  if (rows == null) return RemoteSources.unknown;
  final unlocked = ref.watch(pluginStreamingUnlockedProvider);
  final recent = ref.watch(streamingSlotPreferenceProvider);
  final locked = missing == null
      ? const <String>{}
      : lockedStreamingIds(
          unlocked: unlocked,
          liveStreamingIds: [
            for (final row in rows)
              if (row.isLive && row.playsMusic) row.installId,
          ],
          missingIds: missing.keys.toSet(),
          recent: recent,
        );
  return RemoteSources({
    for (final row in rows)
      row.installId: RemoteSourceEntry(
        name: row.name,
        live: row.isLive,
        account: row.account,
        locked: row.isLive && locked.contains(row.installId),
      ),
  });
});
