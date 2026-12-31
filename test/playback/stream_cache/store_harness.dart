import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_entry_file.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:path/path.dart' as p;

/// Stops the store's disk work at a named step, once per [hold].
class Pauses {
  final hits = <String>[];
  final _gates = <String, Gate>{};

  final _all = <Gate>[];

  Gate hold(String step) {
    final gate = _gates[step] = Gate();
    _all.add(gate);
    return gate;
  }

  /// Lets a failed test end: a store cannot close behind a closed gate.
  void releaseAll() {
    _gates.clear();
    for (final gate in _all) {
      if (!gate._open.isCompleted) gate.release();
    }
  }

  Future<void> call(String step) {
    hits.add(step);
    final gate = _gates.remove(step);
    if (gate == null) return Future.value();
    gate._reached.complete();
    return gate._open.future;
  }
}

class Gate {
  final _reached = Completer<void>();
  final _open = Completer<void>();

  Future<void> get reached => _reached.future;
  void release() => _open.complete();
}

final song = StreamKey(StreamRoute.cloud, 'source', 'music/a.mp3');

StreamEntryInfo info([int total = 100, String track = 'track']) =>
    StreamEntryInfo(trackUid: track, total: total, format: 'mp3');

/// [length] bytes whose values depend on their position and [salt].
Uint8List bytes(int length, [int from = 0, int salt = 0]) => Uint8List.fromList(
  [for (var i = from; i < from + length; i++) (i * 7 + salt) & 0xff],
);

/// The file names under [dir], relative and sorted, the lock files aside.
Future<List<String>> files(Directory dir) async => [
  await for (final e in dir.list(recursive: true, followLinks: false))
    if (e is! Directory && !p.basename(e.path).startsWith(RegExp(r'\.(l|o)')))
      p.relative(e.path, from: dir.path),
]..sort();

/// The disk as it is now, as a crash would leave it. `.lock` is not read:
/// closing a handle of it would release the live store's lock.
Future<Directory> snapshot(Directory dir) async {
  final copy = await Directory.systemTemp.createTemp('snap');
  addTearDown(() => copy.delete(recursive: true));
  for (final name in await files(dir)) {
    final to = File(p.join(copy.path, name));
    await to.parent.create(recursive: true);
    await File(p.join(dir.path, name)).copy(to.path);
  }
  return copy;
}

/// A store that is closed when the test ends.
Future<StreamStore> openStore(Directory dir, {Pauses? pauses}) async {
  final store = StreamStore(dir, pause: pauses?.call);
  addTearDown(store.close);
  // Registered last, so it runs before the close.
  if (pauses != null) addTearDown(pauses.releaseAll);
  await store.ready;
  return store;
}

/// Every stored byte of [copy] from [offset].
Future<List<int>?> readAll(
  StreamStore store,
  StreamCopy copy, [
  int offset = 0,
]) async {
  final reader = await store.openReader(copy);
  final read = await reader?.read(offset, 1 << 30);
  await reader?.close();
  return read;
}
