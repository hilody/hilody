import 'package:logging/logging.dart';

import '../../../foundation/async/cancel_token.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import '../../../plugins/domain/run/source_lyrics_port.dart';
import '../proxy/install_view.dart';
import '../run/streaming_run_client.dart';

final _log = Logger('online.lyrics');

/// `SourceLyricsPort` of the online module: the `music.lyrics` script of a live
/// streaming install, run in that install's queue.
///
/// Nothing runs when the install is locked, gone, or is another account than
/// the track's; a lock state or an install that cannot be read counts as
/// locked (fail closed). The check is made before queueing and again when
/// the turn comes.
class OnlineSourceLyrics implements SourceLyricsPort {
  const OnlineSourceLyrics({
    required this.runs,
    required this.lockedIds,
    required this.viewOf,
  });

  final StreamingRunClient runs;
  final Future<Set<String>> Function() lockedIds;

  /// The live install, or null when it is gone.
  final Future<InstallView?> Function(String installId) viewOf;

  @override
  Future<RunOutcome> run(
    String installId,
    String itemId, {
    String? account,
    CancelToken? cancel,
  }) async {
    try {
      final early = await _refusal(installId, account);
      if (early != null) return early;
      return await runs.lyrics(
        installId,
        itemId,
        cancel: cancel,
        guard: () => _refusal(installId, account),
      );
    } on Object catch (e) {
      // The item id is never logged.
      _log.warning('A source lyrics run failed (${e.runtimeType})');
      return const RunFailed(RunFailReason.internal);
    }
  }

  /// Why nothing may run, or null when the run may go ahead.
  Future<RunOutcome?> _refusal(String installId, String? account) async {
    final bool locked;
    try {
      locked = (await lockedIds()).contains(installId);
    } on Object {
      return const RunUnavailable(RunUnavailableReason.noScript);
    }
    if (locked) return const RunUnavailable(RunUnavailableReason.noScript);
    final InstallView? view;
    try {
      view = await viewOf(installId);
    } on Object {
      return const RunUnavailable(RunUnavailableReason.notInstalled);
    }
    if (view == null || view.account != account) {
      return const RunUnavailable(RunUnavailableReason.notInstalled);
    }
    return null;
  }
}
