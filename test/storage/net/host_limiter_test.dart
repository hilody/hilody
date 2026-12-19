import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/storage/data/net/host_limiter.dart';
import 'package:hilody/src/storage/domain/net/source_net_error.dart';
import 'package:hilody/src/storage/domain/net/source_priority.dart';

import 'support/manual_clock.dart';

class _Cost implements NetworkCost {
  _Cost(this.current);

  @override
  NetworkCostLevel current;
  final _changes = StreamController<NetworkCostLevel>.broadcast();

  void set(NetworkCostLevel level) {
    current = level;
    _changes.add(level);
  }

  @override
  Stream<NetworkCostLevel> get changes => _changes.stream;

  @override
  Future<void> dispose() => _changes.close();
}

/// A pending [HostLimiter.acquire] and what it turned into.
class _Ask {
  _Ask(this.future) {
    future.then<void>(
      (p) {
        permit = p;
      },
      onError: (Object e) {
        error = e as SourceNetError;
      },
    );
  }

  final Future<HostPermit> future;
  HostPermit? permit;
  SourceNetError? error;

  bool get granted => permit != null;
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  const host = 'nas.local:4533';
  late ManualClock clock;
  late _Cost cost;
  late HostLimiter limiter;

  setUp(() {
    clock = ManualClock();
    cost = _Cost(NetworkCostLevel.unmetered);
    limiter = HostLimiter(cost: cost, now: () => clock.now, timer: clock.timer);
  });

  tearDown(() async {
    await limiter.dispose();
    await cost.dispose();
  });

  _Ask ask(SourcePriority p, {String key = host, CancelToken? cancel}) =>
      _Ask(limiter.acquire(key, p, cancel: cancel));

  Future<List<_Ask>> asks(int n, SourcePriority p) async {
    final list = [for (var i = 0; i < n; i++) ask(p)];
    await settle();
    return list;
  }

  group('slots', () {
    test('four scans, one playback and one interactive run at once', () async {
      final scans = await asks(4, SourcePriority.scan);
      final fifth = ask(SourcePriority.scan);
      final play = ask(SourcePriority.playback);
      final browse = ask(SourcePriority.interactive);
      await settle();

      expect(scans.every((a) => a.granted), isTrue);
      expect(fifth.granted, isFalse);
      expect(play.granted, isTrue);
      expect(browse.granted, isTrue);
    });

    test('a third interactive request waits for one of the two', () async {
      final browse = await asks(2, SourcePriority.interactive);
      final third = ask(SourcePriority.interactive);
      await settle();
      expect(browse.every((a) => a.granted), isTrue);
      expect(third.granted, isFalse);

      browse.first.permit!.release();
      await settle();
      expect(third.granted, isTrue);
    });

    test('a waiting scan starts when a scan slot frees, in order', () async {
      final scans = await asks(4, SourcePriority.scan);
      final a = ask(SourcePriority.scan);
      final b = ask(SourcePriority.scan);
      await settle();

      scans[2].permit!.release();
      await settle();
      expect(a.granted, isTrue);
      expect(b.granted, isFalse);
    });

    test('releasing twice frees one slot only', () async {
      final scans = await asks(4, SourcePriority.scan);
      final a = ask(SourcePriority.scan);
      final b = ask(SourcePriority.scan);
      await settle();

      scans[0].permit!
        ..release()
        ..release();
      await settle();
      expect(a.granted, isTrue);
      expect(b.granted, isFalse);
    });

    test('hosts do not share slots', () async {
      await asks(4, SourcePriority.scan);
      final other = ask(SourcePriority.scan, key: 'other.local:80');
      await settle();
      expect(other.granted, isTrue);
    });

    test('a released host takes the next request at once', () async {
      final a = ask(SourcePriority.scan);
      await settle();
      a.permit!.release();
      await settle();
      // A fresh request on the same key still starts at once.
      final b = ask(SourcePriority.scan);
      await settle();
      expect(b.granted, isTrue);
    });
  });

  group('metered network', () {
    test('only two scans run at once', () async {
      cost.set(NetworkCostLevel.metered);
      final scans = await asks(3, SourcePriority.scan);
      expect(scans.where((a) => a.granted), hasLength(2));
    });

    test('unknown counts as metered', () async {
      cost.set(NetworkCostLevel.unknown);
      final scans = await asks(3, SourcePriority.scan);
      expect(scans.where((a) => a.granted), hasLength(2));
    });

    test('playback and browsing keep their room', () async {
      cost.set(NetworkCostLevel.metered);
      await asks(2, SourcePriority.scan);
      final play = ask(SourcePriority.playback);
      final browse = ask(SourcePriority.interactive);
      await settle();
      expect(play.granted && browse.granted, isTrue);
    });

    test('going back to unmetered lets waiting scans in', () async {
      cost.set(NetworkCostLevel.metered);
      final scans = await asks(4, SourcePriority.scan);
      expect(scans.where((a) => a.granted), hasLength(2));

      cost.set(NetworkCostLevel.unmetered);
      await settle();
      expect(scans.every((a) => a.granted), isTrue);
    });
  });

  group('backoff', () {
    test(
      'a rate limit with Retry-After holds scans and browsing until it ends',
      () async {
        final first = ask(SourcePriority.scan);
        await settle();
        first.permit!
          ..reportRateLimited(const Duration(seconds: 30))
          ..release();

        final scan = ask(SourcePriority.scan);
        final browse = ask(SourcePriority.interactive);
        await settle();
        expect([scan, browse].any((a) => a.granted), isFalse);

        clock.advance(const Duration(seconds: 29));
        await settle();
        expect([scan, browse].any((a) => a.granted), isFalse);

        clock.advance(const Duration(seconds: 1));
        await settle();
        expect([scan, browse].every((a) => a.granted), isTrue);
      },
    );

    test('playback does not wait for the backoff', () async {
      final first = ask(SourcePriority.scan);
      await settle();
      first.permit!
        ..reportRateLimited(const Duration(minutes: 3))
        ..release();

      final scan = ask(SourcePriority.scan);
      final play = ask(SourcePriority.playback);
      await settle();
      expect(play.granted, isTrue);
      expect(scan.granted, isFalse);
    });

    test(
      'a playback request that is rate limited backs the others off',
      () async {
        final play = ask(SourcePriority.playback);
        await settle();
        play.permit!
          ..reportRateLimited(const Duration(seconds: 30))
          ..release();

        final scan = ask(SourcePriority.scan);
        final browse = ask(SourcePriority.interactive);
        final next = ask(SourcePriority.playback);
        await settle();
        expect(scan.granted, isFalse);
        expect(browse.granted, isFalse);
        expect(next.granted, isTrue);
      },
    );

    test('a request already running does not stop the others', () async {
      final running = await asks(2, SourcePriority.scan);
      running.first.permit!.reportRateLimited(const Duration(seconds: 10));
      final later = ask(SourcePriority.scan);
      await settle();
      expect(later.granted, isFalse);
      expect(running.last.granted, isTrue);
    });

    test(
      'without Retry-After the wait doubles each time, up to the cap',
      () async {
        Future<Duration> blockedFor() async {
          final a = ask(SourcePriority.interactive);
          await settle();
          a.permit!
            ..reportRateLimited(null)
            ..release();
          final b = ask(SourcePriority.interactive);
          await settle();
          var waited = Duration.zero;
          while (!b.granted) {
            clock.advance(const Duration(seconds: 1));
            waited += const Duration(seconds: 1);
            await settle();
            if (waited > const Duration(minutes: 10)) fail('never unblocked');
          }
          b.permit!.release();
          return waited;
        }

        expect(await blockedFor(), const Duration(seconds: 2));
        expect(await blockedFor(), const Duration(seconds: 4));
        expect(await blockedFor(), const Duration(seconds: 8));
        for (var i = 0; i < 6; i++) {
          await blockedFor();
        }
        expect(await blockedFor(), const Duration(minutes: 5));
      },
    );

    test('a Retry-After beyond the cap is cut to it', () async {
      final a = ask(SourcePriority.scan);
      await settle();
      a.permit!
        ..reportRateLimited(const Duration(hours: 3))
        ..release();
      final b = ask(SourcePriority.scan);
      await settle();
      clock.advance(const Duration(minutes: 5));
      await settle();
      expect(b.granted, isTrue);
    });

    test('a success clears the growing wait', () async {
      final a = ask(SourcePriority.interactive);
      await settle();
      a.permit!
        ..reportRateLimited(null)
        ..release();
      clock.advance(const Duration(seconds: 2));
      final b = ask(SourcePriority.interactive);
      await settle();
      b.permit!
        ..reportSuccess()
        ..release();

      final c = ask(SourcePriority.interactive);
      await settle();
      c.permit!
        ..reportRateLimited(null)
        ..release();
      final d = ask(SourcePriority.interactive);
      await settle();
      clock.advance(const Duration(seconds: 2));
      await settle();
      expect(d.granted, isTrue);
    });

    test('three timeouts in a row block the host, fewer do not', () async {
      Future<void> timeOut() async {
        final a = ask(SourcePriority.scan);
        await settle();
        a.permit!
          ..reportTimeout()
          ..release();
      }

      await timeOut();
      await timeOut();
      final free = ask(SourcePriority.scan);
      await settle();
      expect(free.granted, isTrue);
      free.permit!
        ..reportTimeout()
        ..release();

      final blocked = ask(SourcePriority.scan);
      await settle();
      expect(blocked.granted, isFalse);
      clock.advance(const Duration(seconds: 2));
      await settle();
      expect(blocked.granted, isTrue);
    });

    test('an answer between timeouts restarts the count', () async {
      for (var i = 0; i < 2; i++) {
        final a = ask(SourcePriority.scan);
        await settle();
        a.permit!
          ..reportTimeout()
          ..release();
      }
      final ok = ask(SourcePriority.scan);
      await settle();
      ok.permit!
        ..reportSuccess()
        ..release();
      final again = ask(SourcePriority.scan);
      await settle();
      again.permit!
        ..reportTimeout()
        ..release();

      final next = ask(SourcePriority.scan);
      await settle();
      expect(next.granted, isTrue);
    });

    test('no timer is left running for an idle blocked host', () async {
      final a = ask(SourcePriority.scan);
      await settle();
      a.permit!
        ..reportRateLimited(const Duration(seconds: 30))
        ..release();
      await settle();
      expect(clock.pending, 0);
    });

    test('overlapping success during a rate-limit pause keeps the pause reason until expiry while resetting timeout streak', () async {
      final scan = ask(SourcePriority.scan);
      await settle();
      scan.permit!
        ..reportTimeout()
        ..reportTimeout()
        ..reportRateLimited(const Duration(seconds: 20), statusCode: 503)
        ..release();

      final play = ask(SourcePriority.playback);
      await settle();
      expect(play.granted, isTrue);
      play.permit!
        ..reportSuccess()
        ..release();

      final rl = limiter.rateLimitOf(host);
      expect(rl, isNotNull);
      expect(rl!.statusCode, 503);
      expect(rl.remaining, const Duration(seconds: 20));

      // After the pause expires, rateLimitOf clears and timeout streak was reset.
      clock.advance(const Duration(seconds: 20));
      await settle();
      expect(limiter.rateLimitOf(host), isNull);

      final after = ask(SourcePriority.scan);
      await settle();
      expect(after.granted, isTrue);
      after.permit!
        ..reportTimeout()
        ..release();
      final next = ask(SourcePriority.scan);
      await settle();
      expect(next.granted, isTrue);
      next.permit!.release();
    });

    test('a shorter overlapping 429 does not relabel a longer 503, while a longer one updates both', () async {
      final first = ask(SourcePriority.scan);
      final second = ask(SourcePriority.scan);
      await settle();

      first.permit!
        ..reportRateLimited(const Duration(seconds: 20), statusCode: 503)
        ..release();
      second.permit!
        ..reportRateLimited(const Duration(seconds: 5), statusCode: 429)
        ..release();

      var rl = limiter.rateLimitOf(host)!;
      expect(rl.statusCode, 503);
      expect(rl.remaining, const Duration(seconds: 20));

      final play = ask(SourcePriority.playback);
      await settle();
      play.permit!
        ..reportRateLimited(const Duration(seconds: 30), statusCode: 429)
        ..release();

      rl = limiter.rateLimitOf(host)!;
      expect(rl.statusCode, 429);
      expect(rl.remaining, const Duration(seconds: 30));
    });
  });

  group('cancelling', () {
    test('a cancelled waiter fails with cancelled and takes no slot', () async {
      final scans = await asks(4, SourcePriority.scan);
      final token = CancelToken();
      final doomed = ask(SourcePriority.scan, cancel: token);
      final next = ask(SourcePriority.scan);
      final last = ask(SourcePriority.scan);
      await settle();

      token.cancel();
      await settle();
      expect(doomed.error?.kind, SourceNetErrorKind.cancelled);
      expect(token.listenerCount, 0);

      scans.first.permit!.release();
      await settle();
      // Exactly one slot freed: only the next waiter in line got it.
      expect(next.granted, isTrue);
      expect(last.granted, isFalse);
      expect(doomed.granted, isFalse);
    });

    test('cancelling after the slot was granted keeps the slot held', () async {
      final scans = await asks(3, SourcePriority.scan);
      final token = CancelToken();
      final holder = ask(SourcePriority.scan, cancel: token);
      final waiting = ask(SourcePriority.scan);
      await settle();
      expect(holder.granted, isTrue);
      expect(token.listenerCount, 0);

      token.cancel();
      await settle();
      expect(waiting.granted, isFalse);

      holder.permit!.release();
      await settle();
      expect(waiting.granted, isTrue);
      expect(scans.every((a) => a.granted), isTrue);
    });

    test('an already cancelled token fails without queueing', () async {
      final token = CancelToken()..cancel();
      final a = ask(SourcePriority.scan, cancel: token);
      await settle();
      expect(a.error?.kind, SourceNetErrorKind.cancelled);
    });

    test(
      'a waiter cancelled while the host is blocked leaves quietly',
      () async {
        final first = ask(SourcePriority.scan);
        await settle();
        first.permit!
          ..reportRateLimited(const Duration(seconds: 30))
          ..release();
        final token = CancelToken();
        final waiter = ask(SourcePriority.scan, cancel: token);
        await settle();
        token.cancel();
        await settle();
        expect(waiter.error?.kind, SourceNetErrorKind.cancelled);

        clock.advance(const Duration(seconds: 30));
        await settle();
        final fresh = ask(SourcePriority.scan);
        await settle();
        expect(fresh.granted, isTrue);
      },
    );
  });

  group('dispose', () {
    test('fails the waiters and refuses new requests', () async {
      await asks(4, SourcePriority.scan);
      final waiting = ask(SourcePriority.scan);
      await settle();

      await limiter.dispose();
      await settle();
      expect(waiting.error?.kind, SourceNetErrorKind.cancelled);

      final late = ask(SourcePriority.scan);
      await settle();
      expect(late.error?.kind, SourceNetErrorKind.cancelled);
    });
  });
}
