import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/domain/track_art.dart';

/// Local art of each key in [keys], as the data layer builds an automatic
/// cover.
List<TrackArt> localArts(Iterable<String> keys, {String seed = ''}) => [
  for (final k in keys) TrackArt.local(coverKey: k, seed: seed),
];

extension TrackArtListView on List<TrackArt> {
  /// The local cover keys, in order.
  List<String> get localKeys => [for (final a in this) ?a.coverKey];

  /// The remote refs of the art with no local cover, in order.
  List<RemoteCoverRef> get remoteRefs => [for (final a in this) ?a.remote];
}
