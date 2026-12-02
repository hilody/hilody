import 'dart:async';

import 'mpv_options.dart';
import 'remote_open_coordinator.dart' show remoteOpenWait;

/// How long a held seek waits for the file: after the options are in hand mpv
/// still waits for the proxy's first byte (bounded by the same open wait) and
/// then a segment demand of the same size, so twice [remoteOpenWait].
final seekHoldLimit = remoteOpenWait * 2;

/// Holds the user's seek while mpv has not loaded the file yet.
///
/// A remote open is released to mpv (`loadfile`) well before the file is
/// open: an HLS stream needs its playlist, init and first segment first. A
/// `seek` sent in that window is rejected by mpv and lost. The latest seek is
/// kept here and sent once mpv reports a duration (the same signal
/// `seekToResume` waits for). A new file (new generation) or another playing
/// entry drops it.
class SeekHold {
  SeekHold({
    required this._mpv,
    required this._generation,
    required this._disposed,
    required this._run,
    required this._send,
    required this._entry,
    required this._current,
    this.pollEvery = const Duration(milliseconds: 50),
    Duration? limit,
  }) : limit = limit ?? seekHoldLimit;

  final MpvProperties _mpv;
  final int Function() _generation;
  final bool Function() _disposed;

  /// Runs a task on the engine's command chain.
  final Future<void> Function(Future<void> Function() task) _run;
  final Future<void> Function(Duration position) _send;

  /// The id of the playlist entry mpv is playing now, or null.
  final Future<int?> Function() _entry;

  /// The id of the entry the engine loaded (its tracker), or null.
  final int? Function() _current;
  final Duration pollEvery;

  /// How long to wait for the file before giving the seek up.
  final Duration limit;

  Duration? _held;
  int? _heldEntry;
  int _heldGen = -1;
  int? _waitingGen;

  /// Whether mpv has the file open (it knows its duration).
  Future<bool> loaded() async {
    final seconds = await _mpv.tryDouble('duration');
    return seconds != null && seconds > 0;
  }

  /// A seek made after the file loaded replaces whatever was held.
  void drop() => _held = null;

  /// Keeps [position] (the latest seek wins) and sends it once the file has
  /// loaded, unless a newer file starts first.
  Future<void> hold(Duration position) async {
    final gen = _generation();
    final entry = _current();
    // No loaded entry: nothing is opening, there is nothing to seek in.
    if (entry == null) return;
    _held = position;
    _heldEntry = entry;
    _heldGen = gen;
    if (_waitingGen == gen) return;
    _waitingGen = gen;
    unawaited(_wait(gen));
  }

  Future<void> _wait(int gen) async {
    try {
      final attempts = (limit.inMicroseconds / pollEvery.inMicroseconds).ceil();
      for (var i = 0; i < attempts; i++) {
        if (_disposed() || _generation() != gen) return;
        if (await loaded()) {
          await _run(() => _apply(gen));
          return;
        }
        await Future<void>.delayed(pollEvery);
      }
    } finally {
      if (_waitingGen == gen) _waitingGen = null;
    }
  }

  /// On the chain, so a seek made after the load (`drop`) came first.
  Future<void> _apply(int gen) async {
    final position = _held;
    if (position == null || _heldGen != gen) return;
    if (_disposed() || _generation() != gen) return;
    _held = null;
    // mpv may have moved to another entry without a new load (the file failed
    // and the appended next plays): the seek was meant for the old one.
    if (await _entry() != _heldEntry) return;
    await _send(position);
  }
}
