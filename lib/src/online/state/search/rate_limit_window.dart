import '../../domain/failure/online_failure.dart';

/// When a rate-limited source may be asked again, or null when the failure
/// does not say. Call it once, when the failure arrives, and keep the result
/// in the state: a widget must never derive it again from "now".
DateTime? retryAtOf(OnlineFailure failure, DateTime now) =>
    switch (failure.kind) {
      OnlineFailureKind.paused => failure.until,
      OnlineFailureKind.rateLimited =>
        failure.retryAfter == null ? null : now.add(failure.retryAfter!),
      _ => null,
    };

/// How long the pause was when the failure arrived, for the title of the
/// 429 strip ("Tạm dừng 1 phút"). Fixed once, with [retryAt], so a strip
/// built again later keeps the same title. Null when there is no end.
Duration? rateSpanOf(DateTime? retryAt, DateTime now) =>
    retryAt != null && retryAt.isAfter(now) ? retryAt.difference(now) : null;
