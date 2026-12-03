import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../database/support/test_db.dart';
import 'async_settle.dart';

void main() {
  group('pumpUntil', () {
    testWidgets('returns at once when the condition already holds', (
      tester,
    ) async {
      await pumpUntil(tester, () => true);
    });

    testWidgets('real-work mode moves no fake time while real work runs', (
      tester,
    ) async {
      var timerFired = false;
      var done = false;
      await tester.pumpWidget(const SizedBox());
      // A fake-clock timer that would fire if the wait advanced fake time.
      Timer(const Duration(milliseconds: 5), () => timerFired = true);
      // Real-time work: a timer made inside runAsync fires on the real clock.
      await tester.runAsync(() async {
        Timer(const Duration(milliseconds: 80), () => done = true);
      });
      await pumpUntil(tester, () => done, what: 'real work');
      expect(timerFired, isFalse, reason: 'real-work wait moved fake time');
      await tester.pump(const Duration(milliseconds: 10));
      expect(timerFired, isTrue);
    });

    testWidgets('real-work mode fails naming the real-time bound', (
      tester,
    ) async {
      await expectLater(
        pumpUntil(
          tester,
          () => false,
          timeout: const Duration(milliseconds: 50),
          what: 'never',
        ),
        throwsA(
          isA<TestFailure>().having(
            (e) => e.message,
            'message',
            allOf(contains('never'), contains('real time')),
          ),
        ),
      );
    });

    testWidgets('fake-time mode steps the fake clock and returns', (
      tester,
    ) async {
      var fired = false;
      Timer(const Duration(milliseconds: 20), () => fired = true);
      await pumpUntil(
        tester,
        () => fired,
        step: const Duration(milliseconds: 1),
        maxFake: const Duration(seconds: 1),
      );
      expect(fired, isTrue);
    });

    testWidgets('fake-time mode fails naming the fake-time bound', (
      tester,
    ) async {
      await expectLater(
        pumpUntil(
          tester,
          () => false,
          step: const Duration(milliseconds: 10),
          maxFake: const Duration(milliseconds: 50),
          what: 'timer',
        ),
        throwsA(
          isA<TestFailure>().having(
            (e) => e.message,
            'message',
            allOf(contains('timer'), contains('fake time')),
          ),
        ),
      );
    });

    testWidgets('step without maxFake (and the reverse) asserts', (
      tester,
    ) async {
      expect(
        () => pumpUntil(
          tester,
          () => false,
          step: const Duration(milliseconds: 1),
        ),
        throwsA(isA<AssertionError>()),
      );
      expect(
        () =>
            pumpUntil(tester, () => false, maxFake: const Duration(seconds: 1)),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group('settleIo', () {
    testWidgets('delivers a stream emission to the widget', (tester) async {
      final controller = StreamController<int>();
      addTearDown(controller.close);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: StreamBuilder<int>(
            stream: controller.stream,
            builder: (_, snap) => Text('v${snap.data}'),
          ),
        ),
      );
      controller.add(7);
      await settleIo(tester);
      expect(find.text('v7'), findsOneWidget);
    });

    testWidgets('steps fake time by step per round and can settle', (
      tester,
    ) async {
      var fired = false;
      // Longer than rounds x step (3 x 100 ms): only the settle can fire it.
      Timer(const Duration(milliseconds: 700), () => fired = true);
      await settleIo(
        tester,
        rounds: 3,
        step: const Duration(milliseconds: 100),
      );
      expect(fired, isFalse);
      await settleIo(
        tester,
        rounds: 3,
        step: const Duration(milliseconds: 100),
        andSettle: true,
      );
      expect(fired, isTrue);
    });

    testWidgets('delivers an in-memory drift watch() emission', (tester) async {
      final db = openTestDb();
      addTearDown(db.close);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: StreamBuilder<int>(
            stream: db.select(db.tracks).watch().map((r) => r.length),
            builder: (_, snap) => Text('n${snap.data}'),
          ),
        ),
      );
      await settleIo(tester);
      expect(find.text('n0'), findsOneWidget);
      await tester.runAsync(() async {
        final source = await addSource(db);
        await addTrack(db, source, locator: 'a.mp3');
      });
      await settleIo(tester);
      expect(find.text('n1'), findsOneWidget);
      // Cancelling a drift stream leaves a zero-length timer behind.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 1));
    });
  });

  group('until', () {
    test('accepts an async predicate', () async {
      var n = 0;
      await until(() async => ++n >= 3);
      expect(n, 3);
    });

    test('throws naming what and the bound on timeout', () async {
      await expectLater(
        until(
          () => false,
          timeout: const Duration(milliseconds: 40),
          what: 'a thing',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('a thing'), contains('0:00:00.040000')),
          ),
        ),
      );
    });

    testWidgets('with tester: works from a testWidgets body', (tester) async {
      var real = false;
      await tester.runAsync(() async {
        Timer(const Duration(milliseconds: 20), () => real = true);
      });
      await until(() => real, tester: tester);
      expect(real, isTrue);
    });

    testWidgets('with tester: reaches its deadline instead of hanging', (
      tester,
    ) async {
      await expectLater(
        until(
          () => false,
          tester: tester,
          timeout: const Duration(milliseconds: 40),
        ),
        throwsA(isA<StateError>()),
      );
    });
  });
}
