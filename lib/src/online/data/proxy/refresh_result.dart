import 'dart:async';

import '../../../foundation/async/cancel_token.dart';
import '../../../playback/domain/remote_playback.dart';
import '../../domain/contract/stream_answer.dart';
import 'install_view.dart';
import 'upstream_fetch.dart' show UpstreamResult;

/// Why a refresh was asked: the answer is near its expiry (background), or
/// the origin refused it (a 403 / 410 the caller is waiting on).
enum RefreshCause { early, forbidden }

enum RefreshRefusal { capSpent, earlyDone, noTime, ended }

sealed class RefreshResult {
  const RefreshResult();
}

/// The answer was replaced; [gen] is the playthrough's new answer generation.
final class Refreshed extends RefreshResult {
  const Refreshed(this.answer, this.gen);

  final StreamAnswer answer;
  final int gen;
}

final class RefreshFailed extends RefreshResult {
  const RefreshFailed(this.failure);

  final RemoteFailure failure;
}

final class RefreshRefused extends RefreshResult {
  const RefreshRefused(this.why);

  final RefreshRefusal why;
}

/// The playthrough ended or was cancelled meanwhile: nothing to record.
final class RefreshAbandoned extends RefreshResult {
  const RefreshAbandoned();
}

/// Turns a fresh answer into the swap that installs it. May await (HLS reloads
/// its playlists) within [deadline] and stops when [cancel] fires. It changes
/// nothing itself: the refresh runs the returned swap and bumps the generation
/// in one synchronous step, and only when the run was not dropped meanwhile.
/// `Err(null)` = cancelled.
typedef RefreshAdopt = FutureOr<UpstreamResult<void Function()>> Function(
  StreamAnswer answer, {
  required InstallView view,
  required DateTime deadline,
  required CancelToken cancel,
});
