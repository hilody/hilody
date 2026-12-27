/// The motion of the ball that bounces from word to word. Pure: a time gives
/// the touches it is between ([LyricHops.motion]), and the places of those
/// words give where the ball is ([ballSpot]). Sizes are in em, the font size of
/// a line.
library;

import 'dart:math' as math;

import 'lyrics.dart';

const _maxHop = 500; // ms a hop lasts at most; the rest is waited out
const _baseHeight = .12, _timeHeight = .2, _distanceHeight = .1;
const _farEm = 5.0; // a distance that adds all of [_distanceHeight]
const _fast = 120, _skim = .06; // words closer than this: no hop, no squash
const _bobWait = 800, _bobEvery = 600, _bobHeight = .1;
const _squash = 110, _squashY = .24, _squashX = .2;
const _drop = 500, _dropHeight = .42;

/// How long before its first word the ball starts to fall onto it.
const ballFall = Duration(milliseconds: _drop);
const _footGap = .05; // between the ball and the letters
const _fade = 120; // where one line stands alone: in and out

/// Past this many pixels two baselines are on different rows.
const _rowSlack = 4;

/// The ball, in em.
const ballSize = .34;

/// One touch of the ball: word [word] of line [line], at [time].
class LyricTouch {
  LyricTouch(this.time, this.line, this.word, {required this.drop});

  final Duration time;
  final int line;
  final int word;

  /// Nothing to jump from: the first word, or the one after a line without
  /// word times.
  final bool drop;

  /// The ball is gone from here on: a line without word times starts.
  Duration? out;
}

/// What the ball does at a time: on [from], on the way to [to] ([u] 0 to 1),
/// [bob] em above it while it waits, falling onto it ([drop] 0 to 1).
typedef BallMotion = ({
  LyricTouch from,
  LyricTouch? to,
  double u,
  double sx,
  double sy,
  double bob,
  double? drop,
  double fade,
});

/// Where to stand on a word: the middle of its letters at [x], their baseline
/// and the top to stand on; [em] is their size and [high] that they are
/// accented, Chinese, Japanese or Arabic.
typedef BallPlace = ({
  double x,
  double baseline,
  double top,
  double em,
  bool high,
});

/// The foot of the ball and how it is squashed and faded there.
typedef BallSpot = ({
  double x,
  double y,
  double em,
  double sx,
  double sy,
  double opacity,
});

/// The line that holds the ball while line [active] is the current one (-1 for
/// none): itself when timed word by word, else the next line with words when
/// that one is, for the fall onto it. Null when there is none.
int? ballLine(List<LyricLine> lines, int active) {
  if (active >= 0 && lines[active].words.isNotEmpty) return active;
  for (var i = active + 1; i < lines.length; i++) {
    if (lines[i].isGap) continue;
    return lines[i].words.isEmpty ? null : i;
  }
  return null;
}

/// The touches of a song, in its order.
class LyricHops {
  LyricHops(this.lines) : _alone = false, _end = null {
    var alone = true;
    for (var i = 0; i < lines.length; i++) {
      final words = lines[i].words;
      if (words.isEmpty) {
        if (touches.isNotEmpty) touches.last.out ??= lines[i].time;
        alone = true;
        continue;
      }
      for (var k = 0; k < words.length; k++) {
        touches.add(LyricTouch(words[k].start, i, k, drop: k == 0 && alone));
        alone = false;
      }
    }
  }

  /// The ball of a place that shows line [line] alone: nothing to fall from,
  /// it comes in on the first word and is gone as the next line comes.
  LyricHops.alone(this.lines, int line)
    : _alone = true,
      _end = line + 1 < lines.length ? lines[line + 1].time : null {
    for (final (k, word) in lines[line].words.indexed) {
      touches.add(LyricTouch(word.start, line, k, drop: false));
    }
  }

  final List<LyricLine> lines;
  final List<LyricTouch> touches = [];
  final bool _alone;
  final Duration? _end;

  /// What the ball does at [at] while line [active] is the current one (-1:
  /// none, or not asked); null without a ball. Equal motions draw alike.
  BallMotion? motion(Duration at, {int active = -1}) {
    final motion = _at(at);
    // A line without word times takes the ball away at once: the clock may
    // stand just short of it, and only the fall onto the next one is left.
    return active >= 0 && lines[active].words.isEmpty && motion?.drop == null
        ? null
        : motion;
  }

  BallMotion? _at(Duration at) {
    var low = 0, high = touches.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      touches[mid].time <= at ? low = mid + 1 : high = mid;
    }
    final c = low == 0 ? null : touches[low - 1];
    final n = low < touches.length ? touches[low] : null;
    BallMotion on(
      LyricTouch from, {
      LyricTouch? to,
      double u = 0,
      double sx = 1,
      double sy = 1,
      double bob = 0,
      double? drop,
      double fade = 1,
    }) => (
      from: from,
      to: to,
      u: u,
      sx: sx,
      sy: sy,
      bob: bob,
      drop: drop,
      fade: fade,
    );

    if (!_alone &&
        n != null &&
        (n.drop || c == null) &&
        n.time - at <= _ms(_drop)) {
      return on(n, drop: 1 - _millis(n.time - at) / _drop);
    }
    final end = _end;
    if (c == null ||
        (c.out != null && at >= c.out!) ||
        (end != null && at >= end)) {
      return null;
    }
    final since = _millis(at - c.time);
    var fade = 1.0;
    if (_alone) {
      if (identical(c, touches.first)) fade = math.min(1, since / _fade);
      if (end != null) fade = math.min(fade, _millis(end - at) / _fade);
    }
    final gap = n == null ? double.infinity : _millis(n.time - c.time);
    final next = n != null && !n.drop ? n : null;
    final hop = next == null ? 0.0 : math.min(gap, _maxHop);
    final leaves = gap - hop;
    var sx = 1.0, sy = 1.0;
    if (since < _squash && gap >= _fast) {
      final k = math.sin(math.pi * since / _squash);
      sx += _squashX * k;
      sy -= _squashY * k;
    }
    if (next != null && since >= leaves) {
      final u = (since - leaves) / hop;
      // Round again as soon as it leaves the word.
      final round = math.max(0, 1 - 6 * u);
      return on(
        c,
        to: next,
        u: u,
        sx: 1 + (sx - 1) * round,
        sy: 1 + (sy - 1) * round,
        fade: fade,
      );
    }
    final out = c.out ?? (end == null ? null : end - _ms(_fade));
    final wait = math.min(
      leaves,
      out == null ? double.infinity : _millis(out - c.time),
    );
    var bob = 0.0;
    // None on the last word of a song: the clock stops with it, and the ball
    // would be left in the air.
    if (wait > _bobWait && wait.isFinite) {
      // A whole number of bobs, so the last one ends as the ball leaves.
      final every = wait / math.max(1, (wait / _bobEvery).round());
      bob = _bobHeight * _arc((since % every) / every);
    }
    return on(c, sx: sx, sy: sy, bob: bob, fade: fade);
  }

  /// Whether [motion] changes from one moment to the next.
  static bool moves(BallMotion motion) =>
      motion.to != null ||
      motion.drop != null ||
      motion.bob != 0 ||
      motion.sx != 1 ||
      motion.fade != 1;
}

/// Where the ball of [motion] is, [place] answering for the words it names;
/// null when one of those cannot be asked now.
BallSpot? ballSpot(
  BallMotion motion,
  BallPlace? Function(LyricTouch touch) place,
) {
  final from = place(motion.from);
  if (from == null) return null;
  final em = from.em;
  double foot(BallPlace p) => p.top - _footGap * p.em;
  BallSpot spot(double x, double y, {double opacity = 1}) => (
    x: x,
    y: y,
    em: em,
    sx: motion.sx,
    sy: motion.sy,
    opacity: opacity * motion.fade,
  );

  if (motion.drop case final u?) {
    return spot(
      from.x,
      foot(from) - _dropHeight * em * (1 - u * u),
      opacity: math.min(1, u * 3),
    );
  }
  final target = motion.to;
  if (target == null) return spot(from.x, foot(from) - motion.bob * em);
  final to = place(target);
  if (to == null) return null;
  final gap = _millis(target.time - motion.from.time);
  final far = (to.baseline - from.baseline).abs() > _rowSlack;
  // A new row in no time: no streak over the text, the ball is there at once.
  if (far && gap < _fast) return spot(from.x, foot(from));
  final distance = (to.x - from.x).abs();
  final height =
      (from.high || to.high ? .6 : 1) *
      (gap < _fast
          ? _skim
          : _baseHeight +
                _timeHeight * math.min(gap, _maxHop) / _maxHop +
                _distanceHeight * math.min(1, distance / em / _farEm));
  final u = motion.u;
  final y = foot(from) + (foot(to) - foot(from)) * (far ? u * u : u);
  return spot(from.x + (to.x - from.x) * u, y - height * em * _arc(u));
}

double _arc(double u) => 4 * u * (1 - u);
Duration _ms(int ms) => Duration(milliseconds: ms);
double _millis(Duration d) => d.inMicroseconds / 1000;
