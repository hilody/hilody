import 'dart:async';

import 'package:logging/logging.dart';

import '../domain/equalizer.dart';
import 'mpv_options.dart';

final _log = Logger('MpvEqualizer');

/// Sets the equalizer filter (`af`) of one mpv instance.
///
/// Runs apart from the engine's command chain, and waits for [ready].
/// Replacing `af` drops a few ms of audio, so calls are coalesced: only the
/// newest value is sent, two sends are at least [minGap] apart, and the last
/// value always goes out. A value equal to the one in mpv is not sent. A set
/// that throws is logged and leaves [_sent] as it was, so the next call sends
/// again.
class MpvEqualizer {
  MpvEqualizer({
    required this.console,
    required this.ready,
    required this.isDisposed,
  });

  static const minGap = Duration(milliseconds: 150);

  final MpvConsole console;

  /// Completes when mpv is up and its options are applied.
  final Future<void> Function() ready;
  final bool Function() isDisposed;

  /// A fresh mpv has no filter.
  String _sent = '';
  String _wanted = '';
  Future<void>? _sending;
  Timer? _gapTimer;
  Completer<void>? _gap;
  bool _disposed = false;

  bool get _gone => _disposed || isDisposed();

  /// Completes when [state], or a newer one, is set (or skipped, or failed).
  Future<void> apply(EqualizerState state) {
    if (_gone) return Future.value();
    _wanted = state.mpvFilter;
    return _sending ??= _send();
  }

  Future<void> _send() async {
    // Lets `_sending` be assigned before anything can clear it.
    await null;
    try {
      while (!_gone && _wanted != _sent) {
        await _gap?.future;
        await ready();
        if (_gone || _wanted == _sent) return;
        final af = _wanted;
        try {
          await console.set('af', af);
          _sent = af;
        } on Object catch (e, st) {
          _log.warning('equalizer not applied: $e', e, st);
          // Nothing newer to try: give up until the next call.
          if (_wanted == af) return;
        } finally {
          _startGap();
        }
      }
    } on Object catch (e, st) {
      _log.warning('equalizer not applied: $e', e, st);
    } finally {
      _sending = null;
    }
  }

  void _startGap() {
    if (_disposed) return;
    final gap = _gap = Completer<void>();
    _gapTimer = Timer(minGap, () {
      _gap = null;
      gap.complete();
    });
  }

  void dispose() {
    _disposed = true;
    _gapTimer?.cancel();
    _gap?.complete();
    _gap = null;
  }
}
