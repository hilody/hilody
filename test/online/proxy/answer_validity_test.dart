import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/answer_validity.dart';
import 'package:kanaru/src/online/domain/contract/stream_answer.dart';

final _now = DateTime.utc(2026, 12, 4, 10);
const _margin = Duration(minutes: 2);

StreamAnswer _answer(DateTime? expiresAt) => StreamAnswer(
  url: Uri.parse('https://a.example.test/x'),
  mimeType: 'audio/mpeg',
  container: StreamContainer.mp3,
  expiresAt: expiresAt,
);

void main() {
  group('expired', () {
    test('only an expiry that is not after now counts', () {
      expect(expired(_answer(null), _now), isFalse);
      expect(
        expired(_answer(_now.add(const Duration(seconds: 1))), _now),
        isFalse,
      );
      expect(expired(_answer(_now), _now), isTrue);
      expect(
        expired(_answer(_now.subtract(const Duration(minutes: 5))), _now),
        isTrue,
      );
    });
  });

  group('validUntil', () {
    test('is the expiry minus the margin', () {
      final until = validUntil(
        _answer(_now.add(const Duration(minutes: 10))),
        _now,
        _margin,
      );
      expect(until, _now.add(const Duration(minutes: 8)));
    });

    test('an answer without an expiry is unknown', () {
      expect(validUntil(_answer(null), _now, _margin), isNull);
    });

    test('an expiry inside the margin is unknown', () {
      expect(
        validUntil(
          _answer(_now.add(const Duration(minutes: 1))),
          _now,
          _margin,
        ),
        isNull,
      );
    });

    test('an expiry exactly one margin away is unknown', () {
      expect(validUntil(_answer(_now.add(_margin)), _now, _margin), isNull);
    });

    test('one second past the margin is known', () {
      final until = validUntil(
        _answer(_now.add(_margin + const Duration(seconds: 1))),
        _now,
        _margin,
      );
      expect(until, _now.add(const Duration(seconds: 1)));
    });
  });

  group('earlyDue', () {
    test('unknown is never due', () => expect(earlyDue(null, _now), isFalse));

    test('before the boundary it is not due', () {
      expect(earlyDue(_now.add(const Duration(seconds: 1)), _now), isFalse);
    });

    test('at and after the boundary it is due', () {
      expect(earlyDue(_now, _now), isTrue);
      expect(earlyDue(_now.subtract(const Duration(seconds: 1)), _now), isTrue);
    });
  });
}
