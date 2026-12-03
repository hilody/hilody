import 'package:logging/logging.dart';

import '../domain/replay_gain.dart';
import 'mpv_options.dart';

final _log = Logger('MpvReplayGain');

/// Sets the ReplayGain options of one mpv instance.
///
/// Runs on its own small serial queue, not on the engine's command chain: a
/// `setNext` after an advance must not delay the gain of the new track. It does
/// wait for [ready] (properties set before mpv has started are lost).
///
/// The options are sent only when they differ from the last ones that were set
/// successfully, preamp, then clip, then mode (see
/// [ReplayGainOptions.mpvPairs]). A set that throws (the player is gone) is
/// logged and leaves "last sent" as it was, so the next call sends everything
/// again. media_kit ignores mpv's own error codes, so a value mpv rejects is not
/// seen here; the smoke test reads the values back from real libmpv. The start value
/// is [ReplayGainOptions.engineDefault]: what a fresh mpv has.
class MpvReplayGain {
  MpvReplayGain({
    required this.console,
    required this.ready,
    required this.isDisposed,
  });

  final MpvConsole console;

  /// Completes when mpv is up and its options are applied.
  final Future<void> Function() ready;
  final bool Function() isDisposed;

  ReplayGainOptions _sent = ReplayGainOptions.engineDefault;
  // reuse-ok: serial-chain: ReplayGain queue kept off the engine chain on purpose
  Future<void> _queue = Future.value();

  /// The options set last, successfully.
  ReplayGainOptions get sent => _sent;

  /// Queues [options]; completes when they are set (or skipped, or failed).
  Future<void> apply(ReplayGainOptions options) {
    final next = _queue.then((_) => _apply(options));
    _queue = next;
    return next;
  }

  Future<void> _apply(ReplayGainOptions options) async {
    if (isDisposed() || options == _sent) return;
    try {
      await ready();
      // Disposed, or a call in front of this one already set the same.
      if (isDisposed() || options == _sent) return;
      for (final (name, value) in options.mpvPairs) {
        // A teardown between two sets is normal, not a failure.
        if (isDisposed()) return;
        await console.set(name, value);
      }
      _sent = options;
      _log.fine(
        'replaygain-window: set ${options.mode} done at '
        '${DateTime.now().microsecondsSinceEpoch}',
      );
    } on Object catch (e, st) {
      _log.warning('ReplayGain not applied: $e', e, st);
    }
  }
}
