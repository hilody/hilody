/// What the mark of the current track shows (bars on a cover, the number
/// column of a row, the mini row).
enum KPlayMark {
  /// Sound is coming out: bars that dance.
  playing,

  /// The track is opening or waiting for data: three low bars of equal
  /// height, standing still (no ticker).
  loading,

  /// Stopped on this track: the play glyph.
  paused,
}
