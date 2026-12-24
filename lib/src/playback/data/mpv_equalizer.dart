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
/// again. A value mpv itself refuses is not seen here (media_kit ignores its
/// error codes); the smoke test reads `af` back from real libmpv.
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

  /// The newest state not looked at yet. Its filter is worked out only when it
  /// is sent: a drag brings many more states than sends.
  EqualizerState? _next;
  Future<void>? _sending;
  Timer? _gapTimer;
  Completer<void>? _gap;
  bool _disposed = false;

  bool get _gone => _disposed || isDisposed();

  /// Completes when [state], or a newer one, is set (or skipped, or failed).
  Future<void> apply(EqualizerState state) {
    if (_gone) return Future.value();
    _next = state;
    return _sending ??= _send();
  }

  Future<void> _send() async {
    try {
      while (!_gone && _next != null) {
        await _gap?.future;
        await ready();
        if (_gone) return;
        final af = _next!.mpvFilter;
        _next = null;
        if (af == _sent) continue;
        try {
          await console.set('af', af);
          _sent = af;
        } on Object catch (e, st) {
          _log.warning('equalizer not applied: $e', e, st);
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
