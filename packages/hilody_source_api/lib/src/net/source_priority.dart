/// How urgent a request to a source server is; the host limiter gives each
/// level its own room.
enum SourcePriority {
  /// Library scan and sync: the shared queue per host.
  scan,

  /// A person waits on it: browsing a server, checking a form.
  interactive,

  /// Audio the player is reading right now.
  playback,
}
