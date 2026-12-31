import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_cache/byte_ranges.dart';

void main() {
  test('overlapping and touching spans merge, in any order', () {
    final r = ByteRanges([(40, 50), (0, 10), (20, 30)]);
    r.add(10, 20);
    expect(r.ranges, [(0, 30), (40, 50)]);
    r.add(25, 45);
    r.add(60, 60);
    expect(r.ranges, [(0, 50)]);
    expect(r.length, 50);
    expect(r.end, 50);
  });

  test('missing returns only the gaps of the asked span', () {
    final r = ByteRanges([(10, 20), (30, 40)]);
    expect(r.missing(0, 50), [(0, 10), (20, 30), (40, 50)]);
    expect(r.missing(15, 35), [(20, 30)]);
    expect(r.missing(12, 18), isEmpty);
    expect(r.missing(20, 30), [(20, 30)]);
  });

  test('the present run at an offset and the next one', () {
    final r = ByteRanges([(10, 20), (30, 40)]);
    expect(r.availableEnd(10), 20);
    expect(r.availableEnd(19), 20);
    expect(r.availableEnd(20), isNull);
    expect(r.availableEnd(0), isNull);
    expect(r.nextStart(0), 10);
    expect(r.nextStart(10), 30);
    expect(r.nextStart(30), isNull);
  });

  test('complete only when one span covers the whole size', () {
    expect(ByteRanges([(0, 10)]).covers(10), isTrue);
    expect(ByteRanges([(1, 10)]).covers(10), isFalse);
    expect(ByteRanges([(0, 4), (5, 10)]).covers(10), isFalse);
    expect(ByteRanges().covers(0), isFalse);
  });
}
