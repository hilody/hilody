import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/search/rate_limit_window.dart';

void main() {
  final now = DateTime(2026, 11, 28, 12);

  test('a paused source gives its end', () {
    final until = now.add(const Duration(minutes: 2));
    expect(
      retryAtOf(OnlineFailure(OnlineFailureKind.paused, until: until), now),
      until,
    );
  });

  test('a rate limit with retry-after counts from now', () {
    expect(
      retryAtOf(
        const OnlineFailure(
          OnlineFailureKind.rateLimited,
          retryAfter: Duration(seconds: 45),
        ),
        now,
      ),
      now.add(const Duration(seconds: 45)),
    );
  });

  test('no known time gives null', () {
    expect(
      retryAtOf(const OnlineFailure(OnlineFailureKind.rateLimited), now),
      isNull,
    );
    expect(
      retryAtOf(const OnlineFailure(OnlineFailureKind.paused), now),
      isNull,
    );
    expect(
      retryAtOf(const OnlineFailure(OnlineFailureKind.server), now),
      isNull,
    );
  });

  test('the span is the pause length at the start, null without an end', () {
    expect(
      rateSpanOf(now.add(const Duration(minutes: 1)), now),
      const Duration(minutes: 1),
    );
    expect(rateSpanOf(null, now), isNull);
    expect(rateSpanOf(now.subtract(const Duration(seconds: 1)), now), isNull);
  });
}
