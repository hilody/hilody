import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/duration_delta.dart';

void main() {
  group('durationDelta', () {
    const song = Duration(minutes: 4, seconds: 12);
    DurationDelta? delta(int seconds) =>
        durationDelta(Duration(seconds: 252 + seconds), song);

    test('equal length is "±0 s"', () {
      expect(delta(0), const DurationDelta(DurationDeltaKind.equal, 0));
      expect(
        durationDelta(const Duration(milliseconds: 252400), song),
        const DurationDelta(DurationDeltaKind.equal, 0),
        reason: '0.4 s rounds to nothing',
      );
    });

    test('within 3 s it is the signed seconds, not a warning', () {
      expect(delta(-2), const DurationDelta(DurationDeltaKind.shorter, 2));
      expect(delta(1), const DurationDelta(DurationDeltaKind.longer, 1));
      expect(delta(3)!.beyond, isFalse);
      expect(delta(-3)!.beyond, isFalse);
    });

    test('beyond 3 s it is signed seconds and a warning', () {
      expect(
        delta(4),
        const DurationDelta(DurationDeltaKind.longer, 4, beyond: true),
      );
      expect(
        delta(-5),
        const DurationDelta(DurationDeltaKind.shorter, 5, beyond: true),
      );
    });

    test('a gap just over 3 s rounds up, never to a "+3 s"', () {
      expect(
        durationDelta(const Duration(milliseconds: 255400), song),
        const DurationDelta(DurationDeltaKind.longer, 4, beyond: true),
      );
    });

    test('boundaries follow the gate, on microseconds', () {
      DurationDelta? at(int micros) =>
          durationDelta(song + Duration(microseconds: micros), song);
      expect(at(2500000), const DurationDelta(DurationDeltaKind.longer, 3));
      expect(at(2400000), const DurationDelta(DurationDeltaKind.longer, 2));
      expect(at(3000000)!.beyond, isFalse);
      expect(at(3000500)!.beyond, isTrue);
      expect(at(3000500)!.seconds, 4);
    });

    test('unknown on either side: no difference', () {
      expect(durationDelta(null, song), isNull);
      expect(durationDelta(song, null), isNull);
    });
  });
}
