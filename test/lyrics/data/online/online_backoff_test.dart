import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/data/online/online_backoff.dart';

void main() {
  var now = DateTime.utc(2026, 11, 23, 12);
  var random = 0.0;
  late OnlineBackoff backoff;
  setUp(() {
    now = DateTime.utc(2026, 11, 23, 12);
    random = 0.0;
    backoff = OnlineBackoff(now: () => now, random: () => random);
  });

  Duration waitOf(String id) => backoff.of(id)!.until.difference(now);

  test('at least 60 s, up to 30 % more by the jitter', () {
    backoff.failed('a', network: true);
    expect(waitOf('a'), const Duration(seconds: 60));
    random = 1;
    backoff.failed('b', network: true);
    expect(waitOf('b'), const Duration(seconds: 78));
  });

  test('a longer Retry-After wins, clamped to 1 s .. 15 min', () {
    backoff.failed('a', network: true, retryAfter: const Duration(minutes: 5));
    expect(waitOf('a'), const Duration(minutes: 5));
    backoff.failed('b', network: true, retryAfter: const Duration(hours: 3));
    expect(waitOf('b'), const Duration(minutes: 15));
    backoff.failed('c', network: true, retryAfter: Duration.zero);
    expect(waitOf('c'), const Duration(seconds: 60));
  });

  test('a pause never gets shorter', () {
    backoff.failed('a', network: true, retryAfter: const Duration(minutes: 5));
    backoff.failed('a', network: true);
    expect(waitOf('a'), const Duration(minutes: 5));
  });

  test('a source pauses alone and the pause ends with time', () {
    backoff.failed('a', network: false);
    expect(backoff.of('b'), isNull);
    expect(backoff.of('a')!.network, isFalse);
    now = now.add(const Duration(seconds: 61));
    expect(backoff.of('a'), isNull);
    expect(backoff.snapshot(), isEmpty);
  });

  test('clear lifts every pause', () {
    backoff.failed('a', network: true);
    backoff.failed('b', network: true);
    expect(backoff.snapshot().keys, {'a', 'b'});
    backoff.clear();
    expect(backoff.snapshot(), isEmpty);
  });

  group('failures over shown lyrics', () {
    test('the third failure rests the source for 15 minutes from then', () {
      backoff.failedOver('song', 'a');
      backoff.failedOver('song', 'a');
      expect(backoff.restingOf('song'), isEmpty);
      now = now.add(const Duration(minutes: 2));
      backoff.failedOver('song', 'a');
      expect(backoff.restingOf('song'), {
        'a': now.add(const Duration(minutes: 15)),
      });
    });

    test('a count lives until the source could be asked again, not until '
        'the failure', () {
      final until = now.add(const Duration(minutes: 20));
      backoff.failedOver('song', 'a', until: until);
      // The wait is over; the count is 10 minutes old, not 30.
      now = until.add(const Duration(minutes: 10));
      backoff.failedOver(
        'song',
        'a',
        until: now.add(const Duration(minutes: 20)),
      );
      now = now.add(const Duration(minutes: 20, seconds: 1));
      backoff.failedOver('song', 'a');
      expect(backoff.restingOf('song').keys, {'a'});
    });

    test('the rest ends 15 minutes after the source could be asked again', () {
      final until = now.add(const Duration(minutes: 20));
      for (var i = 0; i < 3; i++) {
        backoff.failedOver('song', 'a', until: until);
      }
      expect(backoff.restingOf('song'), {
        'a': until.add(const Duration(minutes: 15)),
      });
    });

    test('a wait that is already over counts as now', () {
      for (var i = 0; i < 3; i++) {
        backoff.failedOver(
          'song',
          'a',
          until: now.subtract(const Duration(minutes: 5)),
        );
      }
      expect(backoff.restingOf('song'), {
        'a': now.add(const Duration(minutes: 15)),
      });
    });

    test('counts are per song and per source', () {
      for (var i = 0; i < 2; i++) {
        backoff.failedOver('song', 'a');
        backoff.failedOver('song', 'b');
        backoff.failedOver('other', 'a');
      }
      expect(backoff.restingOf('song'), isEmpty);
      backoff.failedOver('song', 'a');
      expect(backoff.restingOf('song').keys, {'a'});
      expect(backoff.restingOf('other'), isEmpty);
    });

    test('after the rest the count starts at 0 and the rest is dropped', () {
      for (var i = 0; i < 3; i++) {
        backoff.failedOver('song', 'a');
      }
      now = now.add(const Duration(minutes: 15, seconds: 1));
      expect(backoff.restingOf('song'), isEmpty);
      backoff.failedOver('song', 'a');
      backoff.failedOver('song', 'a');
      expect(backoff.restingOf('song'), isEmpty);
      backoff.failedOver('song', 'a');
      expect(backoff.restingOf('song').keys, {'a'});
    });

    test('two old failures do not count towards the next one', () {
      backoff.failedOver('song', 'a');
      backoff.failedOver('song', 'a');
      now = now.add(const Duration(hours: 3));
      backoff.failedOver('song', 'a');
      expect(backoff.restingOf('song'), isEmpty);
      backoff.failedOver('song', 'a');
      backoff.failedOver('song', 'a');
      expect(backoff.restingOf('song').keys, {'a'});
    });

    test('clear lifts counts and rests', () {
      backoff.failedOver('song', 'a');
      backoff.failedOver('song', 'a');
      backoff.clear();
      backoff.failedOver('song', 'a');
      expect(backoff.restingOf('song'), isEmpty);
      for (var i = 0; i < 2; i++) {
        backoff.failedOver('song', 'b');
      }
      backoff.failedOver('song', 'b');
      expect(backoff.restingOf('song').keys, {'b'});
      backoff.clear();
      expect(backoff.restingOf('song'), isEmpty);
    });

    test('a failure over lyrics sets no wait of its own', () {
      backoff.failedOver('song', 'a');
      expect(backoff.of('a'), isNull);
    });
  });
}
