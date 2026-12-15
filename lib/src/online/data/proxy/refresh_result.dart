import 'dart:async';

import '../../../foundation/async/cancel_token.dart';
import '../../domain/contract/stream_answer.dart';
import 'install_view.dart';
import 'upstream_fetch.dart' show UpstreamResult;

export '../../../playback/data/stream_proxy/stream_renewal.dart';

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
