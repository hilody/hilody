import 'dart:async';

import 'package:hilody/src/playback/state/stream_store_provider.dart';

/// The stream cache without a disk, for pages under fake time.
class FakeStreamCache implements StreamCacheStorage {
  FakeStreamCache({this.bytes = 0});

  int bytes;
  int cleared = 0;
  bool failClear = false;
  bool failWouldDrop = false;
  Completer<void>? sizeGate;
  Completer<void>? clearGate;
  final _changes = StreamController<void>.broadcast();

  @override
  String get id => 'stream_cache';

  @override
  bool locked = false;

  @override
  bool outOfSpace = false;

  bool knowsSpace = true;

  @override
  Future<bool> keepsReserve() async => knowsSpace;

  @override
  Future<void> get ready => Future.value();

  @override
  Stream<void> get changes => _changes.stream;

  void changed() => _changes.add(null);

  @override
  Future<int> sizeBytes() async {
    await sizeGate?.future;
    return bytes;
  }

  @override
  Future<void> clear() async {
    cleared++;
    await clearGate?.future;
    if (failClear) {
      // Like the store: songs are forgotten, their bytes stay and are counted.
      changed();
      throw StateError('clear failed');
    }
    bytes = 0;
  }

  @override
  Future<int> wouldDrop(int mb) async {
    if (failWouldDrop) throw StateError('measure failed');
    final over = bytes - (mb << 20);
    return over > 0 ? over : 0;
  }
}
