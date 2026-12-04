import '../../domain/contract/stream_answer.dart';

/// Until when [answer] may be used: its expiry minus [margin], or null when
/// that is not after [now] or the answer has no expiry (unknown: the
/// forbidden path handles a stale one).
DateTime? validUntil(StreamAnswer answer, DateTime now, Duration margin) {
  final expiry = answer.expiresAt;
  if (expiry == null) return null;
  final until = expiry.subtract(margin);
  return until.isAfter(now) ? until : null;
}

/// Whether an answer valid until [until] should be refreshed in the
/// background now. Unknown (null) is never due.
bool earlyDue(DateTime? until, DateTime now) =>
    until != null && !until.isAfter(now);

/// Whether [answer] is past its expiry already: a request with it is
/// refused, so only the forbidden path may renew it.
bool expired(StreamAnswer answer, DateTime now) {
  final expiry = answer.expiresAt;
  return expiry != null && !expiry.isAfter(now);
}
