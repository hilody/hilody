/// What the player is waiting for while the user wants sound.
enum LoadingKind {
  /// Nothing to wait for: music plays, or playback is not wanted.
  none,

  /// The file of the current entry is not open yet.
  opening,

  /// The file is open but makes no sound (data ran out, a seek into a part
  /// that is not loaded, a slow start).
  stalled,
}

/// The loading state of the current entry, one value with one clock.
///
/// [kind] other than [LoadingKind.none] means the bars stand still. [shown]
/// is true once 0.5 s of silence passed: the ring and the loading text appear.
class PlaybackLoading {
  const PlaybackLoading({
    required this.entryId,
    required this.kind,
    this.shown = false,
  });

  static const none = PlaybackLoading(entryId: null, kind: LoadingKind.none);

  final int? entryId;
  final LoadingKind kind;
  final bool shown;

  /// True while the file of the current entry is not open.
  bool get isOpening => kind == LoadingKind.opening;

  @override
  bool operator ==(Object other) =>
      other is PlaybackLoading &&
      other.entryId == entryId &&
      other.kind == kind &&
      other.shown == shown;

  @override
  int get hashCode => Object.hash(entryId, kind, shown);

  @override
  String toString() => 'PlaybackLoading($entryId, ${kind.name}, shown: $shown)';
}
