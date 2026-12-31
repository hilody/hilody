import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../database/state/database_providers.dart';
import '../../platform/state/platform_providers.dart';
import '../data/stream_cache/stream_store.dart';
import 'playback_providers.dart';
import 'player_ready.dart';

/// The size limit of the stream cache; zero keeps it off: no folder is made
/// and playback asks the database and the network nothing more. Raised once
/// the settings can show the cache, clear it and switch it off.
const streamStoreCapBytes = 0;

final streamStoreCapProvider = Provider<int>((_) => streamStoreCapBytes);

/// The one stream cache of the app, null while it is off. Only the main
/// isolate may read it (the folder lock works within one isolate). Nothing
/// waits for its opening scan: until that ends, songs play from the network.
final streamStoreProvider = Provider<StreamStore?>((ref) {
  final cap = ref.watch(streamStoreCapProvider);
  if (cap <= 0) return null;
  final store = StreamStore(
    Directory(p.join(ref.watch(appPathsProvider).cacheDir.path, 'stream')),
    capBytes: cap,
    queueOrder: () => _queueOrder(ref),
  );
  ref.onDispose(() => unawaited(store.close()));
  return store;
});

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
