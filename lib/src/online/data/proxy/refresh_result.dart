import 'dart:async';

import '../../../playback/domain/remote_playback.dart';
import '../../domain/contract/stream_answer.dart';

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

/// Swaps the playthrough's state to [answer]. May await (HLS reloads its
/// playlists), bounded by [deadline]; must make its swap in one synchronous
/// step at its end, after its own ended / dead check. Null = adopted. A
/// callback with nothing to await returns synchronously, so the refresh bumps
/// the generation in the same step as the swap.
typedef RefreshAdopt = FutureOr<RemoteFailure?> Function(
  StreamAnswer answer,
  DateTime deadline,
);
