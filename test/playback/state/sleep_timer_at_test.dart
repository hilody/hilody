import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/state/sleep_timer_provider.dart';

import '../support/sleep_timer_harness.dart';

void main() {
  late SleepHarness s;
  setUp(() async {
    s = await SleepHarness.create();
    await s.play();
    // An odd second, so a start by whole minutes would miss the time.
    s.h.now += 37123 - s.h.now % 60000;
  });
  tearDown(() => s.close());

  DateTime ahead(Duration d) =>
      DateTime.fromMillisecondsSinceEpoch(s.h.now + d.inMilliseconds);

  test('stops at exactly the time asked for, with a full bar', () {
    final at = ahead(
      const Duration(minutes: 34, seconds: 22, milliseconds: 877),
    );
    expect(s.timer.startAt(at), isTrue);
    expect(s.state.mode, SleepTimerMode.minutes);
    expect(s.state.endsAt, at);
    expect(s.state.remaining, const Duration(minutes: 34, seconds: 23));
    expect(s.state.setLength, s.state.remaining);
  });

  test('12 hours ahead is taken, past it or not ahead is refused', () async {
    s.timer.startTracks(3);
    final before = s.state;
    const most = Duration(hours: 12);
    expect(s.timer.startAt(ahead(Duration.zero)), isFalse);
    expect(s.timer.startAt(ahead(const Duration(seconds: -1))), isFalse);
    expect(s.timer.startAt(ahead(most + const Duration(seconds: 1))), isFalse);
    expect(s.state, before);
    // The player still has the policy: the timer goes on counting songs.
    s.timer.addTracks(1);
    expect(s.state.tracksLeft, 4);
    expect(s.timer.startAt(ahead(most)), isTrue);
    expect(s.state.mode, SleepTimerMode.minutes);
  });

  test('a refusal leaves a running countdown alone', () async {
    s.timer.startMinutes(10);
    final before = s.state;
    expect(s.timer.startAt(ahead(const Duration(hours: 13))), isFalse);
    expect(s.state, before);
    await s.pass(const Duration(minutes: 4));
    expect(s.state.remaining, const Duration(minutes: 6));
  });

  test('refused before the player is attached', () async {
    final late = await SleepHarness.create(playerCreated: false);
    addTearDown(late.close);
    expect(late.timer.startAt(ahead(const Duration(minutes: 5))), isFalse);
    expect(late.state, const SleepTimerState.off());
  });

  test('holding, +5 and the end behave as Phút does', () async {
    s.timer.startAt(ahead(const Duration(minutes: 10, seconds: 23)));
    s.timer.pauseCounting();
    await s.pass(const Duration(minutes: 30));
    expect(s.state.remaining, const Duration(minutes: 10, seconds: 23));
    s.timer.resumeCounting();
    s.timer.addMinutes(5);
    expect(s.state.remaining, const Duration(minutes: 15, seconds: 23));
    await s.pass(const Duration(minutes: 16));
    await s.pass(const Duration(seconds: 11));
    expect(s.state, const SleepTimerState.off());
    expect(s.h.engine.commands, contains('pause'));
  });
}
