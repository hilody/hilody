import '../../../foundation/async/cancel_token.dart';
import 'run_outcome.dart';

/// Runs the optional `music.lyrics` script of a streaming plugin for one track.
/// Implemented by the online module (it owns the plugin's run queue); the
/// lyrics module reads the answer.
abstract interface class SourceLyricsPort {
  /// Runs [installId]'s `music.lyrics` script for [itemId] in that install's queue.
  /// [account] is the account the track was saved under: it must be the live
  /// install's.
  ///
  /// Never throws. `RunCancelled(caller)` only when [cancel] fired; a wait
  /// over the limit and a run cut twice are `RunBusy`.
  Future<RunOutcome> run(
    String installId,
    String itemId, {
    String? account,
    CancelToken? cancel,
  });
}

/// The port when nothing provides one: no source has lyrics.
class NoSourceLyrics implements SourceLyricsPort {
  const NoSourceLyrics();

  @override
  Future<RunOutcome> run(
    String installId,
    String itemId, {
    String? account,
    CancelToken? cancel,
  }) async => const RunUnavailable(RunUnavailableReason.noScript);
}
