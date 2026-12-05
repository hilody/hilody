import 'remote_covers.dart';
import 'track_info.dart';

/// Where the picture of one item comes from: the local cover key, the plugin
/// cover it falls back to, and the seed that colours the placeholder. A local
/// cover always wins; [remote] is only read when [coverKey] is null.
///
/// There is no public constructor with an optional remote ref, so a surface
/// cannot forget it by omission: a track goes through [TrackArt.of], local
/// album / folder / artist art through [TrackArt.local], a plugin card
/// through [TrackArt.remote].
class TrackArt {
  const TrackArt._({required this.coverKey, required this.seed, this.remote});

  /// The art of a track row: its local cover key and, for a plugin song, the
  /// remote cover it falls back to.
  factory TrackArt.of(TrackInfo info) => TrackArt._(
    coverKey: info.coverKey,
    seed: info.coverSeed,
    remote: info.remote == null ? null : remoteCoverOfTrack(info.remote!),
  );

  /// No art: the placeholder (empty slot, nothing loaded yet).
  static const TrackArt none = TrackArt._(coverKey: null, seed: '');

  /// [TrackArt.of] of [info], or [none] while there is no track.
  factory TrackArt.ofOrNone(TrackInfo? info) =>
      info == null ? none : TrackArt.of(info);

  /// Local art only (album, folder, artist, an empty slot): never a remote.
  const TrackArt.local({required String? coverKey, required String seed})
    : this._(coverKey: coverKey, seed: seed);

  /// The art of a plugin item (a card, or a plugin song not in the library)
  /// with no local cover.
  const TrackArt.remote(RemoteCoverRef ref, {required String seed})
    : this._(coverKey: null, seed: seed, remote: ref);

  /// Cover key of the local cache file; null when there is none.
  final String? coverKey;

  /// Seeds the placeholder colours.
  final String seed;

  /// The plugin cover shown when [coverKey] is null; null = none.
  final RemoteCoverRef? remote;

  /// The same art with another local key ([key] null drops the local cover);
  /// the remote ref stays.
  TrackArt withCoverKey(String? key) =>
      TrackArt._(coverKey: key, seed: seed, remote: remote);

  /// The same art with another placeholder seed.
  TrackArt withSeed(String value) =>
      TrackArt._(coverKey: coverKey, seed: value, remote: remote);

  @override
  bool operator ==(Object other) =>
      other is TrackArt &&
      coverKey == other.coverKey &&
      seed == other.seed &&
      remote == other.remote;

  @override
  int get hashCode => Object.hash(coverKey, seed, remote);

  @override
  String toString() =>
      'TrackArt(local: ${coverKey != null}, remote: ${remote != null})';
}
