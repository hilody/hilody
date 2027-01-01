/// What a streaming plugin offers beyond `music.search`, which every streaming
/// manifest must have.
class OnlineCapabilities {
  const OnlineCapabilities({
    this.plays = true,
    this.autocomplete = false,
    this.home = false,
    this.genre = false,
    this.album = false,
    this.playlist = false,
    this.artist = false,
    this.related = false,
    this.resolve = false,
  });

  factory OnlineCapabilities.fromScripts(Iterable<String> scriptKeys) {
    final keys = scriptKeys.toSet();
    return OnlineCapabilities(
      plays: keys.contains('music.stream'),
      autocomplete: keys.contains('music.suggest'),
      home: keys.contains('music.home'),
      genre: keys.contains('music.genre'),
      album: keys.contains('music.album'),
      playlist: keys.contains('music.playlist'),
      artist: keys.contains('music.artist'),
      related: keys.contains('music.related'),
      resolve: keys.contains('music.link'),
    );
  }

  /// It has `music.stream`; false is a view-only source.
  final bool plays;
  final bool autocomplete;
  final bool home;
  final bool genre;
  final bool album;
  final bool playlist;
  final bool artist;
  final bool related;
  final bool resolve;

  /// A radio queues the songs like one: they must be playable.
  bool get radio => related && plays;
}
