/// The kind of cover on the phone Now Playing page.
enum NowPlayingCoverKind {
  /// The rounded square under the top of the page.
  square,

  /// The picture from the top edge of the screen, fading into the page.
  bleed,

  /// The picture from the top edge with a round lower edge, the seek bar
  /// bent along it.
  arc,

  /// A record behind the album cover, in the square's place.
  disc,

  /// A large record from the top edge of the screen whose tonearm seeks.
  turntable,
}
