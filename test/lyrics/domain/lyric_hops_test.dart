import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyric_hops.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';

Duration _ms(int ms) => Duration(milliseconds: ms);

/// A line at [time] with a word at each of [starts].
LyricLine _line(int time, List<int> starts) => LyricLine(
  _ms(time),
  'a ' * starts.length,
  words: [
    for (final (i, s) in starts.indexed)
      LyricWord(_ms(s), _ms(s + 100), i * 2, i * 2 + 1),
  ],
);

/// Words 100 px apart on one row, 20 px tall letters.
BallPlace _place(LyricTouch t) => (
  x: 50.0 + 100 * t.word,
  baseline: 100.0 + 40 * t.line,
  top: 80.0 + 40 * t.line,
  em: 20.0,
  high: false,
);

const _rest = 80.0 - .05 * 20;

void main() {
  BallSpot? at(LyricHops hops, int ms) {
    final motion = hops.motion(_ms(ms));
    return motion == null ? null : ballSpot(motion, _place);
  }

  test('at the time of each word the ball stands on it, and 2 ms before it '
      'has not got there', () {
    final hops = LyricHops([
      _line(1000, [1000, 1400, 2600]),
    ]);
    for (final (word, time) in [(0, 1000), (1, 1400), (2, 2600)]) {
      final spot = at(hops, time)!;
      expect(spot.x, 50.0 + 100 * word);
      expect(spot.y, _rest);
      if (word == 0) continue;
      final before = at(hops, time - 2)!;
      expect(
        (before.x - spot.x).abs() + (before.y - spot.y).abs(),
        greaterThan(0.2),
      );
    }
  });

  test('no hop is higher than 0.42 em; words closer than 120 ms are skimmed '
      'at 0.06 em without a squash', () {
    // 900 ms apart and far: the highest there is.
    final slow = LyricHops([
      _line(0, [0, 900, 1800]),
    ]);
    var top = _rest;
    for (var t = 0; t < 1800; t += 5) {
      top = [top, at(slow, t)!.y].reduce((a, b) => a < b ? a : b);
    }
    expect((_rest - top) / 20, inInclusiveRange(.35, .42 + 1e-9));

    final fast = LyricHops([
      _line(0, [0, 100, 200]),
    ]);
    var low = _rest;
    for (var t = 0; t < 200; t += 5) {
      final spot = at(fast, t)!;
      low = [low, spot.y].reduce((a, b) => a < b ? a : b);
      expect((spot.sx, spot.sy), (1, 1));
    }
    expect((_rest - low) / 20, closeTo(.06, .005));
  });

  test('a ball hops lower over letters with marks, and falls faster on its '
      'way to a row below', () {
    final hops = LyricHops([
      _line(0, [0, 900]),
      _line(1000, [1900]),
    ]);
    BallSpot at(int ms, {bool high = false}) => ballSpot(
      hops.motion(_ms(ms))!,
      (t) {
        final p = _place(t);
        return (x: p.x, baseline: p.baseline, top: p.top, em: p.em, high: high);
      },
    )!;
    double rise({required bool high}) =>
        [for (var t = 400; t < 900; t += 5) (_rest - at(t, high: high).y) / 20]
            .reduce((a, b) => a > b ? a : b);
    expect(rise(high: true), closeTo(rise(high: false) * .6, .001));
    // Half way down to the next row: a quarter of the fall, and the hop.
    final half = at(1650);
    expect(half.y, closeTo(_rest + 40 * .25 - (.12 + .2 + .1) * 20, .01));
  });

  test('the ball is squashed on a touch and round again in the air', () {
    final hops = LyricHops([
      _line(0, [0, 150]),
    ]);
    expect(at(hops, 20)!.sy, lessThan(1));
    final flying = at(hops, 100)!;
    expect((flying.sx, flying.sy), (1, 1));
  });

  test('a long wait bobs in place and ends as the ball leaves', () {
    // 2100 ms: 500 of hop, 1600 waited in three bobs.
    final hops = LyricHops([
      _line(0, [0, 2100]),
    ]);
    final motions = [for (var t = 0; t <= 1600; t += 10) hops.motion(_ms(t))!];
    expect(motions.where((m) => m.bob > .09), isNotEmpty);
    expect(hops.motion(_ms(1599))!.bob, lessThan(.002));
    expect(hops.motion(_ms(1600))!.to, isNotNull);
    expect(at(hops, 1600)!.x, 50);
  });

  test('the ball does not bob on the last word of the song', () {
    final hops = LyricHops([
      _line(0, [0]),
    ]);
    for (var t = 0; t < 3000; t += 50) {
      expect(hops.motion(_ms(t))!.bob, 0);
    }
  });

  test('a ball at rest has one motion until it leaves', () {
    final hops = LyricHops([
      _line(0, [0, 900]),
    ]);
    expect(hops.motion(_ms(200)), hops.motion(_ms(380)));
    expect(LyricHops.moves(hops.motion(_ms(200))!), isFalse);
    expect(LyricHops.moves(hops.motion(_ms(600))!), isTrue);
  });

  test('a line without words takes the ball away at once, and the next word '
      'is fallen onto half a second before', () {
    final hops = LyricHops([
      _line(1000, [1000]),
      LyricLine(_ms(2000), ''),
      _line(5000, [5000]),
    ]);
    expect(at(hops, 1999), isNotNull);
    expect(at(hops, 2000), isNull);
    expect(at(hops, 4499), isNull);
    final falling = at(hops, 4750)!;
    // Above where it will stand on the third line.
    expect(falling.y, lessThan(160 - 1 - 1));
    expect(falling.opacity, 1);
    // The first word of the song too.
    expect(at(hops, 750), isNotNull);
    expect(at(hops, 400), isNull);
  });

  test('a row with no place is not drawn on', () {
    final hops = LyricHops([
      _line(0, [0]),
      _line(1000, [1000]),
    ]);
    final motion = hops.motion(_ms(900))!;
    expect(motion.to!.line, 1);
    expect(ballSpot(motion, (t) => t.line == 0 ? _place(t) : null), isNull);
  });

  test('a new row in no time is not streaked to', () {
    final hops = LyricHops([
      _line(0, [0]),
      _line(100, [100]),
    ]);
    final motion = hops.motion(_ms(50))!;
    final spot = ballSpot(motion, _place)!;
    expect((spot.x, spot.y), (50, _rest));
  });

  test('which line holds the ball', () {
    final lines = [
      LyricLine(_ms(100), 'only the line'),
      LyricLine(_ms(200), ''),
      _line(300, [300]),
      LyricLine(_ms(400), ''),
    ];
    expect(ballLine(lines, -1), isNull);
    expect(ballLine(lines, 0), 2);
    expect(ballLine(lines, 1), 2);
    expect(ballLine(lines, 2), 2);
    expect(ballLine(lines, 3), isNull);
    expect(ballLine(lines.sublist(2), -1), 0);
  });
}
