/// Where playback started; written to play_log (context_kind/ref) and kept
/// in a saved queue, whose list shows it as the source line
/// ("From playlist Chill Hits").
enum PlayContextKind {
  songs,
  album,
  artist,
  genre,
  language,
  folder,
  favorites,
  selection,
  queue,
  playlist,
  history,
  mostPlayed,

  /// A shelf of the Home page; [PlayContext.ref] is the shelf id.
  home,
}

/// [ref] is the encoded key (album/artist/genre/language) or the folder
/// `'<sourceUid>:<folderKey>'`; [label] is the display name captured at play
/// time (no lookup later).
class PlayContext {
  const PlayContext(this.kind, {this.ref, this.label});

  final PlayContextKind kind;
  final String? ref;
  final String? label;

  @override
  bool operator ==(Object other) =>
      other is PlayContext &&
      other.kind == kind &&
      other.ref == ref &&
      other.label == label;

  @override
  int get hashCode => Object.hash(kind, ref, label);

  @override
  String toString() => 'PlayContext($kind, ref: $ref, label: $label)';
}
