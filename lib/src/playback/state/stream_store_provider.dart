import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../database/state/database_providers.dart';
import '../../foundation/domain/stored_data.dart';
import '../../platform/domain/setting.dart';
import '../../platform/state/platform_providers.dart';
import '../../platform/state/settings_providers.dart';
import '../data/stream_cache/stream_store.dart';
import '../domain/playback_settings.dart';
import 'playback_providers.dart';
import 'player_ready.dart';

/// The one stream cache of the app, also while it is off (a limit of zero
/// stores nothing and empties the folder). Only the main isolate may read it
/// (the folder lock works within one isolate). Nothing waits for its opening
/// scan: until that ends, songs play from the network.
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
