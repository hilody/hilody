import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show TableUpdateQuery, innerJoin;
import 'package:flutter/foundation.dart' show setEquals, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../database/database.dart';
import '../../database/state/database_providers.dart';
import '../../extension/state/extension_providers.dart';
import '../../extension/state/extension_registry.dart';
import '../../foundation/async/serial_chain.dart';
import '../../foundation/domain/stored_data.dart';
import '../../platform/domain/network_cost.dart';
import '../../platform/domain/setting.dart';
import '../../platform/state/network_cost_provider.dart';
import '../../platform/state/platform_providers.dart';
import '../../platform/state/settings_providers.dart';
import '../../plugins/state/plugin_store_providers.dart';
import '../data/stream_cache/next_filler.dart';
import '../data/stream_cache/stream_entry_file.dart';
import '../data/stream_cache/stream_store.dart';
import '../domain/playback_settings.dart';
import 'playback_providers.dart';
import 'player_ready.dart';

final _log = Logger('playback.stream_cache');

/// The one stream cache of the app, also while it is off (a limit of zero
/// stores nothing and empties the folder). Only the main isolate may read it
/// (the folder lock works within one isolate). Until its opening scan ends,
/// songs play from the network.
final streamStoreProvider = Provider<StreamStore>((ref) {
  // Read, not watched: a new limit goes into the same store. Another store
  // would not get the folder, and playback would be rebuilt mid-song.
  final settings = ref.read(settingsStoreProvider);
  int cap() => readSetting(settings, streamCacheMbSetting) << 20;
  final store = StreamStore(
    Directory(p.join(ref.watch(appPathsProvider).cacheDir.path, 'stream')),
    capBytes: cap(),
    queueOrder: () => _queueOrder(ref),
  );
  // The store's changes, not a provider's: Riverpod pauses those while nothing
  // listens to this provider.
  final changes = settings.changes
      .where((key) => key == streamCacheMbSetting.key)
      .listen((_) {
        final bytes = cap();
        unawaited(store.setCap(bytes));
        // The limit alone leaves the song that is playing.
        if (bytes == 0) unawaited(store.clear());
      });
  ref.onDispose(() {
    unawaited(changes.cancel());
    unawaited(store.close());
  });
  return store;
});

/// Downloads the next song into the stream cache, for both proxy routes.
final nextFillerProvider = Provider<NextFiller>((ref) {
  final settings = ref.read(settingsStoreProvider);
  final network = ref.read(networkCostProvider);
  final store = ref.watch(streamStoreProvider);
  final filler = NextFiller(
    allowed: () =>
        readSetting(settings, preloadNextSetting) &&
        network.current == NetworkCostLevel.unmetered &&
        store.enabled &&
        store.capBytes > 0,
    changes: [
      network.changes,
      // After the store's own listener, so a new limit is in place.
      settings.changes.where(
        (key) =>
            key == preloadNextSetting.key || key == streamCacheMbSetting.key,
      ),
    ],
  );
  ref.onDispose(filler.close);
  return filler;
});

/// `tracks.id` of the songs stored whole that an open would still play: rows
/// and menus show them as playable without the network. One query each time the
/// set of stored songs changes, none while there are none.
final cachedTrackIdsProvider = StreamProvider.autoDispose<Set<int>>((ref) {
  final store = ref.watch(streamStoreProvider);
  final db = ref.watch(appDatabaseProvider);
  final configs = ref.watch(pluginConfigStoreProvider);
  final registry = ref.watch(extensionRegistryProvider);
  final out = StreamController<Set<int>>();
  final work = SerialChain();
  Set<String>? asked;
  Set<int>? sent;
  Future<void> refresh() async {
    if (out.isClosed) return;
    final songs = store.wholeSongs();
    final codes = songs.keys.toSet();
    if (setEquals(asked, codes)) return;
    asked = codes;
    var ids = <int>{};
    try {
      if (songs.isNotEmpty) {
        ids = await _playableTracks(
          db,
          store,
          (install) async => (await configs.read(install)).values,
          registry,
          songs.values.toSet(),
        );
      }
    } on Object catch (e) {
      _log.warning('stored songs unread: ${e.runtimeType}');
      // Rows keep what they show until the next change asks again.
      asked = null;
      ids = sent ?? ids;
    }
    if (!out.isClosed && !setEquals(sent, ids)) out.add(sent = ids);
  }

  void later() => unawaited(work.run(refresh));
  final changes = store.changes.listen((_) => later());
  // A rescanned file or a changed plugin setting outdates copies without the
  // store changing.
  final rows = db
      .tableUpdates(TableUpdateQuery.onAllTables([db.pluginData, db.tracks]))
      .listen((_) {
        asked = null;
        later();
      });
  unawaited(store.ready.then((_) => later()));
  ref.onDispose(() {
    unawaited(changes.cancel());
    unawaited(rows.cancel());
    unawaited(out.close());
  });
  return out.stream;
});

/// Of the tracks [uids] name, those whose copy the open would take: the rules
/// of the cloud and plugin routes, over one query.
Future<Set<int>> _playableTracks(
  AppDatabase db,
  StreamStore store,
  Future<Map<String, Object?>> Function(String installId) config,
  ExtensionRegistry registry,
  Set<String> uids,
) async {
  final query =
      db.select(db.tracks).join([
          innerJoin(db.sources, db.sources.id.equalsExp(db.tracks.sourceId)),
        ])
        ..where(db.tracks.uid.isIn(uids))
        ..where(db.sources.deletedAt.isNull());
  final signatures = <String, String>{};
  final ids = <int>{};
  for (final row in await query.get()) {
    final track = row.readTable(db.tracks);
    final source = row.readTable(db.sources);
    final plugin = source.kind == SourceKind.plugin;
    // By the locator as it is now: a moved song has another key.
    final copy = store.whole(
      StreamKey(
        plugin ? StreamRoute.plugin : StreamRoute.cloud,
        source.uid,
        track.locator,
      ),
    );
    if (copy == null) continue;
    final bool plays;
    if (plugin) {
      final install = source.root;
      if (install == null) continue;
      plays =
          copy.info.configSignature ==
          (signatures[install] ??= streamConfigSignature(
            await config(install),
          ));
    } else {
      plays =
          cloudRowStreams(track.status, track.scanError) &&
          copy.info.stillMatches(
            sizeBytes: track.sizeBytes,
            revision: track.revision,
            refreshesSongs:
                registry
                    .cloudSource(source.kind)
                    ?.source
                    .traits
                    .refreshesSongs ??
                false,
          );
    }
    if (plays) ids.add(track.id);
  }
  return ids;
}

/// [cachedTrackIdsProvider] once, for the menus: whether any of [ids] is in it.
Future<bool> readTrackCached(
  ProviderContainer container,
  Iterable<int> ids, {
  Duration limit = const Duration(milliseconds: 500),
}) async {
  final hold = container.listen(cachedTrackIdsProvider, (_, _) {});
  try {
    final cached = await container
        .read(cachedTrackIdsProvider.future)
        .timeout(limit);
    return ids.any(cached.contains);
  } on Object catch (e) {
    _log.fine('stored songs unknown: ${e.runtimeType}');
    return false;
  } finally {
    hold.close();
  }
}

/// The stream cache as stored data: its size, clearing it and its state.
class StreamCacheStorage implements StoredData {
  StreamCacheStorage(this._store);

  final StreamStore _store;

  @override
  String get id => 'stream_cache';

  @override
  Future<int> sizeBytes() => _store.measure();

  @override
  Future<void> clear() async {
    if (!await _store.clear()) throw StateError('stream cache not cleared');
  }

  /// Completes once [locked] is known.
  Future<void> get ready => _store.ready;

  /// Another window has the folder: nothing here may delete or resize.
  bool get locked => !_store.enabled;

  /// Nothing more is stored: the disk is nearly full.
  bool get outOfSpace => _store.outOfSpace;

  /// Whether part of the disk is left free: false when the system cannot say
  /// how much there is.
  Future<bool> keepsReserve() => _store.keepsReserve();

  Stream<void> get changes => _store.changes;

  /// The bytes a limit of [mb] would delete now.
  Future<int> wouldDrop(int mb) => _store.wouldDrop(mb << 20);
}

final streamCacheStorageProvider = Provider<StreamCacheStorage>(
  (ref) => StreamCacheStorage(ref.watch(streamStoreProvider)),
);

/// Asked only when the store has to give something up.
Future<List<String>> _queueOrder(Ref ref) async {
  // Reading the player before something else created it would create it.
  if (!ref.mounted || !ref.read(playerCreatedProvider)) return const [];
  final view = await ref.read(playerControllerProvider).queueView.first;
  if (!ref.mounted) return const [];
  final db = ref.read(appDatabaseProvider);
  final ids = [for (final item in view.items) item.trackId.value];
  final uids = <int, String>{};
  for (final some in ids.slices(500)) {
    final query = db.selectOnly(db.tracks)
      ..addColumns([db.tracks.id, db.tracks.uid])
      ..where(db.tracks.id.isIn(some));
    for (final row in await query.get()) {
      uids[row.read(db.tracks.id)!] = row.read(db.tracks.uid)!;
    }
  }
  return streamEvictionOrder([for (final id in ids) uids[id]], view.current);
}

/// [uids] of the queue in play order, turned into the order to give them up:
/// what was played, oldest first, then what is still to come, farthest first,
/// and the current song last.
@visibleForTesting
List<String> streamEvictionOrder(List<String?> uids, int? current) {
  final at = current ?? -1;
  return [
    for (var i = 0; i < at; i++) ?uids[i],
    for (var i = uids.length - 1; i > at; i--) ?uids[i],
    if (at >= 0) ?uids[at],
  ];
}
