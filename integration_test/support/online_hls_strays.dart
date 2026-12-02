/// Old-body strays after a far seek.
///
/// After mpv's new GET at slot [k], the origin log holds the fetches of two
/// bodies: the new one (slot [k], then k + 1, k + 2 ... in order, as mpv
/// reads on) and the old one, which keeps demanding and prefetching around
/// its own frontier until the socket close reaches it. Far seeks are at least
/// 20 minutes apart, so the old frontier is nowhere near [k]. [fetched] is
/// the slots fetched after that GET, in arrival order; the new body's are the
/// run that is contiguous from [k] (one slot earlier is allowed for the
/// prefetch of a body that started just below), every other slot is a stray.
List<int> strayFetches(List<int> fetched, int k) {
  final seen = fetched.toSet();
  var end = k;
  while (seen.contains(end + 1)) {
    end++;
  }
  return [
    for (final f in fetched)
      if (f < k - 1 || f > end) f,
  ];
}

/// The most strays one far seek may leave. Observed: about 2 per seek (the
/// old body's next demand and its prefetch before its socket is closed, e.g.
/// slots 12 and 13 with the old frontier at 11). 3 allows one more for
/// scheduling. Counted after `strayFetchSettle`, when a body that never
/// stops has had time to show it. Reading from slot 0 again, or a body that never stops, gives
/// dozens, so the bound still catches them.
const maxStrayFetches = 3;

/// How long playback goes on after the landing before the strays are counted.
const strayFetchSettle = Duration(seconds: 3);
