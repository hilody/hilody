import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/remote_open_coordinator.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import '../support/manual_open_clock.dart';

EngineToken _t(int entry, [int handoff = 1]) =>
    EngineToken(entryId: entry, generation: 1, handoff: handoff);

const _grace = Duration(milliseconds: 300);
const _wait = Duration(seconds: 46);

/// A port whose answers the test releases.
class _Port {
  final calls = <Uri>[];
  final signals = <Future<void>>[];
  final answers = <Completer<RemoteOpenOptions?>>[];

  Future<RemoteOpenOptions?> call(Uri uri, {required Future<void> abandoned}) {
    calls.add(uri);
    signals.add(abandoned);
    final c = Completer<RemoteOpenOptions?>();
    answers.add(c);
    return c.future;
  }
}

void main() {
  late _Port port;
  late ManualOpenClock clock;
  late RemoteOpenCoordinator open;

  setUp(() {
    port = _Port();
    clock = ManualOpenClock();
    open = RemoteOpenCoordinator(
      port.call,
      grace: _grace,
      wait: _wait,
      clock: clock,
    );
  });

  /// Lets the grace pass and the port call start.
  void passGrace() => clock.advance(_grace);

  tearDown(() => open.abandonAll());

  PendingOpen current(String url, {int entry = 1}) =>
      open.beginCurrent(_t(entry), url, play: true, start: Duration.zero);

  test('a newer current within the grace never reaches the port', () async {
    final first = current('http://h/a');
    final second = current('http://h/b', entry: 2);
    expect(first.abandonedSignal.isCompleted, isTrue);
    expect((await first.outcome).result, OpenResult.abandoned);
    passGrace();
    expect(port.calls, [Uri.parse('http://h/b')]);
    port.answers.single.complete(const RemoteOpenOptions('mp3'));
    final out = await second.outcome;
    expect(out.result, OpenResult.options);
    expect(out.options!.format, 'mp3');
  });

  test('an answer of null is refused', () async {
    final p = current('http://h/a');
    passGrace();
    port.answers.single.complete(null);
    expect((await p.outcome).result, OpenResult.refused);
  });

  test('a port that throws is refused, not a crash', () async {
    final o = RemoteOpenCoordinator(
      (uri, {required abandoned}) => throw StateError('boom'),
      grace: Duration.zero,
      wait: _wait,
      clock: clock,
    );
    final p = o.beginCurrent(
      _t(1),
      'http://h/a',
      play: true,
      start: Duration.zero,
    );
    expect((await p.outcome).result, OpenResult.refused);
  });

  test('a port that never answers times out and signals the port', () async {
    final p = current('http://h/a');
    passGrace();
    clock.advance(_wait);
    final out = await p.outcome;
    expect(out.result, OpenResult.timedOut);
    expect(clock.pendingTimers, 0);
    expect(p.abandonedSignal.isCompleted, isTrue);
    await port.signals.single;
  });

  test('a late answer after the timeout changes nothing', () async {
    final p = current('http://h/a');
    passGrace();
    clock.advance(_wait);
    expect((await p.outcome).result, OpenResult.timedOut);
    port.answers.single.complete(const RemoteOpenOptions('mp3'));
    await pumpEventQueue();
    expect((await p.outcome).result, OpenResult.timedOut);
  });

  test('play, pause, seek and setNext during the wait are taken over', () {
    final p = current('http://h/a');
    final next = EngineMedia.remote(_t(2, 2), 'http://h/b');
    expect(open.onPlayPause(false), isTrue);
    expect(open.onSeek(const Duration(seconds: 30)), isTrue);
    expect(open.onSetNext(next), isTrue);
    expect(p.play, isFalse);
    expect(p.start, const Duration(seconds: 30));
    expect(p.next, same(next));
    open.release(p);
    expect(open.onPlayPause(true), isFalse);
    expect(open.onSeek(Duration.zero), isFalse);
    expect(open.onSetNext(null), isFalse);
  });

  test('a next with the same URL is adopted: one call, no grace', () async {
    final n = open.beginNext(_t(2, 2), 'http://h/b');
    expect(port.calls, [
      Uri.parse('http://h/b'),
    ], reason: 'no grace for a next');
    final c = current('http://h/b', entry: 2);
    expect(identical(c, n), isTrue);
    expect(open.next, isNull);
    port.answers.single.complete(const RemoteOpenOptions('mov'));
    expect((await c.outcome).options!.format, 'mov');
    expect(port.calls, hasLength(1));
  });

  test(
    'an adopted next that was refused refuses the current at once',
    () async {
      final n = open.beginNext(_t(2, 2), 'http://h/b');
      port.answers.single.complete(null);
      await n.outcome;
      final c = current('http://h/b', entry: 2);
      expect((await c.outcome).result, OpenResult.refused);
      expect(port.calls, hasLength(1));
    },
  );

  test('releaseNext clears only the identical next', () {
    final stale = open.beginNext(_t(2, 2), 'http://h/b');
    final n = open.beginNext(_t(3, 3), 'http://h/c');
    open.releaseNext(stale);
    expect(open.next, same(n));
    open.releaseNext(n);
    expect(open.next, isNull);
    expect(n.abandonedSignal.isCompleted, isFalse);
  });

  test('a next already in mpv is not adopted', () async {
    final n = open.beginNext(_t(2, 2), 'http://h/b')..slotted = true;
    final c = current('http://h/b', entry: 2);
    expect(identical(c, n), isFalse);
    expect(n.abandonedSignal.isCompleted, isTrue);
    passGrace();
    expect(port.calls, hasLength(2));
  });

  test('a current for another URL abandons the pending next', () {
    final n = open.beginNext(_t(2, 2), 'http://h/b');
    current('http://h/c', entry: 3);
    expect(n.abandonedSignal.isCompleted, isTrue);
    expect(open.next, isNull);
  });

  test('a replaced next is abandoned; the same URL keeps its resolve', () {
    final n1 = open.beginNext(_t(2, 2), 'http://h/b');
    final same = open.beginNext(_t(2, 3), 'http://h/b');
    expect(identical(n1, same), isTrue);
    expect(same.token, _t(2, 3));
    expect(port.calls, hasLength(1));
    final other = open.beginNext(_t(3, 4), 'http://h/c');
    expect(n1.abandonedSignal.isCompleted, isTrue);
    expect(identical(open.next, other), isTrue);
  });

  test('abandonNextExcept keeps the adoptable URL only', () {
    final n = open.beginNext(_t(2, 2), 'http://h/b');
    open.abandonNextExcept('http://h/b');
    expect(n.abandonedSignal.isCompleted, isFalse);
    open.abandonNextExcept(null);
    expect(n.abandonedSignal.isCompleted, isTrue);
    expect(open.next, isNull);
  });

  test(
    'abandonAll completes every signal synchronously and ends the wait',
    () async {
      final c = current('http://h/a');
      passGrace();
      final n = open.beginNext(_t(2, 2), 'http://h/b');
      open.abandonAll();
      expect(c.abandonedSignal.isCompleted, isTrue);
      expect(n.abandonedSignal.isCompleted, isTrue);
      expect((await c.outcome).result, OpenResult.abandoned);
      expect(open.current, isNull);
      expect(open.next, isNull);
    },
  );

  test('no timer fires after an abandon', () async {
    final c = current('http://h/a');
    open.abandonAll();
    expect(clock.pendingTimers, 0, reason: 'grace timer cancelled');
    clock.advance(_wait + _grace);
    expect(port.calls, isEmpty);
    expect((await c.outcome).result, OpenResult.abandoned);
  });

  group('adopting a failed resolve', () {
    Future<PendingOpen> failedNext(Future<void> Function() fail) async {
      final n = open.beginNext(_t(2, 2), 'http://h/b');
      await fail();
      await n.outcome;
      return n;
    }

    test('a refusal is adopted inside the window', () async {
      final n = await failedNext(
        () async => port.answers.single.complete(null),
      );
      clock.advance(remoteFailureAdoptWindow);
      final c = current('http://h/b', entry: 2);
      expect(identical(c, n), isTrue);
      expect((await c.outcome).result, OpenResult.refused);
      expect(port.calls, hasLength(1));
    });

    test('a refusal older than the window asks the port again', () async {
      final n = await failedNext(
        () async => port.answers.single.complete(null),
      );
      clock.advance(remoteFailureAdoptWindow + const Duration(seconds: 1));
      final c = current('http://h/b', entry: 2);
      expect(identical(c, n), isFalse);
      passGrace();
      expect(port.calls, hasLength(2));
    });

    test('a timeout follows the same window', () async {
      final n = open.beginNext(_t(2, 2), 'http://h/b');
      clock.advance(_wait);
      expect((await n.outcome).result, OpenResult.timedOut);
      clock.advance(remoteFailureAdoptWindow + const Duration(seconds: 1));
      expect(identical(open.beginNext(_t(2, 3), 'http://h/b'), n), isFalse);
      expect(port.calls, hasLength(2));
    });

    test('a successful resolve stays adoptable however old', () async {
      final n = open.beginNext(_t(2, 2), 'http://h/b');
      port.answers.single.complete(const RemoteOpenOptions('mp3'));
      await n.outcome;
      clock.advance(const Duration(minutes: 30));
      expect(identical(current('http://h/b', entry: 2), n), isTrue);
      expect(port.calls, hasLength(1));
    });
  });

  test('a current keeps the pending next that is handed along again', () {
    final n = open.beginNext(_t(2, 2), 'http://h/b');
    open.beginCurrent(
      _t(1),
      'http://h/a',
      play: true,
      start: Duration.zero,
      next: EngineMedia.remote(_t(2, 3), 'http://h/b'),
    );
    expect(n.abandonedSignal.isCompleted, isFalse);
    expect(identical(open.next, n), isTrue);
  });
}
