import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/body_pace.dart';
import 'package:hilody/src/online/data/proxy/playthroughs.dart';
import 'package:hilody/src/playback/data/stream_proxy/silence_deadline.dart';

import '../../online/proxy/support/proxy_world.dart';

class _Pace with BodyPace {
  _Pace(this.hub) {
    startPace();
  }

  @override
  final Playthroughs hub;

  @override
  bool stopped = false;

  @override
  void emit(Uint8List piece) {}
}

void main() {
  late ProxyWorld w;
  late _Pace pace;
  late SilenceDeadline deadline;

  setUp(() async {
    w = await ProxyWorld.start();
    pace = _Pace(w.playthroughs);
    deadline = SilenceDeadline(pace);
  });
  tearDown(() => w.close());

  Duration budget() => w.limits.demandBudget;

  test('a new body counts from its start', () {
    expect(deadline.left(), budget());
    w.manual.advance(const Duration(seconds: 10));
    expect(deadline.left(), budget() - const Duration(seconds: 10));
  });

  test('the last byte moves the basis', () {
    w.manual.advance(const Duration(seconds: 30));
    pace.lastByteAt = w.manual.now();
    w.manual.advance(const Duration(seconds: 5));
    expect(deadline.left(), budget() - const Duration(seconds: 5));
  });

  test('a resume after a pause starts the count again', () {
    pace.lastByteAt = w.manual.now();
    pace.paused();
    w.manual.advance(const Duration(minutes: 10));
    // A paused client is no silence.
    expect(deadline.left(), budget());
    pace.resumed();
    expect(deadline.left(), budget());
    w.manual.advance(const Duration(seconds: 3));
    expect(deadline.left(), budget() - const Duration(seconds: 3));
  });

  test('cap never exceeds what is left and is never negative', () {
    w.manual.advance(const Duration(seconds: 35));
    expect(
      deadline.cap(const Duration(seconds: 15)),
      const Duration(seconds: 5),
    );
    expect(
      deadline.cap(const Duration(seconds: 2)),
      const Duration(seconds: 2),
    );
    w.manual.advance(const Duration(seconds: 10));
    expect(deadline.cap(const Duration(seconds: 15)), Duration.zero);
  });

  test(
    'within gives the result, or null at the deadline, and no timer stays',
    () async {
      final quick = Future.value(7);
      expect(await deadline.within(quick), 7);
      expect(w.manual.pendingTimers, 0);

      final slow = Completer<int>();
      final waiting = deadline.within(slow.future);
      w.manual.advance(budget());
      expect(await waiting, isNull);
      expect(w.manual.pendingTimers, 0);
    },
  );
}
