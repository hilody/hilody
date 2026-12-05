import 'dart:async';

import 'package:logging/logging.dart';

import '../../media/domain/remote_covers.dart';
import '../../media/domain/remote_track_info.dart';

final _log = Logger('MediaSessionRemoteArt');

/// Holds the cover load of the entry the system controls show, so the art of
/// a plugin's song reaches the notification as a local file once it is on
/// disk. Only the `file:` address of the cached 1024 px JPEG is ever handed
/// out: never a link a plugin gave.
///
/// One load at a time. A new entry takes its load before the old one is
/// released, so the cache never evicts or cancels a file the controls still
/// show; an answer for an entry that is no longer current is dropped.
class RemoteArtTracker {
  RemoteArtTracker({required this.loadOf, required this.onArt});

  /// Starts an urgent load of the cover of [remote].
  final RemoteCoverLoad Function(RemoteTrackInfo remote) loadOf;

  /// The art of [entry] is ready. Only called while [entry] is current.
  final void Function(int entry, Uri art) onArt;

  int? _entry;
  Uri? _art;
  RemoteCoverLoad? _load;
  Timer? _retry;
  bool _retried = false;
  int _generation = 0;

  /// Follows [entry]. Asking for the entry already followed keeps its load.
  void track(int entry, RemoteTrackInfo remote) {
    if (_entry == entry && _load != null) {
      // The item was rebuilt without its art (the entry was left and came
      // back before the lookup ended): hand the art over again.
      final art = _art;
      if (art != null) {
        final generation = _generation;
        scheduleMicrotask(() {
          if (generation == _generation && _entry == entry) onArt(entry, art);
        });
      }
      return;
    }
    _entry = entry;
    _art = null;
    _retried = false;
    _start(entry, remote);
  }

  void _start(int entry, RemoteTrackInfo remote) {
    _retry?.cancel();
    _retry = null;
    final generation = ++_generation;
    final RemoteCoverLoad next;
    try {
      next = loadOf(remote);
    } on Object catch (e) {
      _log.warning('cover load for the media controls: $e');
      _release();
      return;
    }
    // The new load is held before the old one goes.
    final old = _load;
    _load = next;
    old?.release();
    unawaited(_await(next, entry, remote, generation));
  }

  Future<void> _await(
    RemoteCoverLoad load,
    int entry,
    RemoteTrackInfo remote,
    int generation,
  ) async {
    final RemoteCoverResult result;
    try {
      result = await load.result;
    } on Object catch (e) {
      _log.fine('cover for the media controls: $e');
      return;
    }
    if (generation != _generation || _entry != entry) return;
    switch (result) {
      case RemoteCoverFiles(:final fullPath):
        final art = _art = Uri.file(fullPath);
        onArt(entry, art);
      case RemoteCoverNone(:final retryAt):
        if (retryAt == null || _retried) return;
        _retried = true;
        final wait = retryAt.difference(DateTime.now());
        _retry = Timer(wait.isNegative ? Duration.zero : wait, () {
          _retry = null;
          if (generation == _generation && _entry == entry) {
            _start(entry, remote);
          }
        });
    }
  }

  void _release() {
    final old = _load;
    _load = null;
    old?.release();
  }

  /// Nothing is shown any more (stop, queue cleared, local entry, dispose):
  /// releases the load. Answers still in flight are dropped.
  void clear() {
    _generation++;
    _entry = null;
    _art = null;
    _retry?.cancel();
    _retry = null;
    _release();
  }
}
