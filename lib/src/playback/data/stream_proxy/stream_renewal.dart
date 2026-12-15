import '../../domain/remote_playback.dart';

abstract interface class StreamRenewal {
  Future<RefreshResult> refresh(
    RefreshCause cause, {
    required DateTime deadline,
  });
}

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

  final Object answer;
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
