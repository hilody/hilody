import '../../../media/domain/remote_covers.dart';
import '../../../media/domain/remote_track_info.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_info.dart';

/// Cover keys for a playlist's automatic cover: walks [inOrder] (playlist
/// order), groups tracks by [group] (an album, or one track without album),
/// skips tracks with no cover, and returns the cover key of the first
/// [limit] distinct groups. A group seen again counts once, and a cover key already
/// picked is skipped (the first track in order wins).
List<String> pickAutoCoverKeys(
  Iterable<({String group, String? coverKey})> inOrder, {
  int limit = 4,
}) {
  final groups = <String>{};
  final picked = <String>{};
  final keys = <String>[];
  for (final item in inOrder) {
    if (keys.length >= limit) break;
    final key = item.coverKey;
    if (key == null) continue;
    if (picked.contains(key) || !groups.add(item.group)) continue;
    picked.add(key);
    keys.add(key);
  }
  return keys;
}

/// One song as the automatic cover sees it: its album group, its local cover
/// key (null when it has none) and, for a plugin song with no local cover but
/// a remote one, its track id.
typedef AutoCoverCandidate = ({
  String group,
  String? coverKey,
  int? remoteTrackId,
});

/// Track ids whose remote covers fill the slots the local covers left empty
/// (`limit - localCount` of them): local covers always come first, so the
/// result is empty when 4 are already taken. Walks [inOrder] as
/// [pickAutoCoverKeys] does: a song with a local cover or with no remote cover
/// is skipped, a group seen again counts once, and a group that already has a
/// local cover is not drawn twice.
List<int> pickAutoRemoteIds(
  Iterable<AutoCoverCandidate> inOrder, {
  required int localCount,
  int limit = 4,
}) {
  final slots = limit - localCount;
  if (slots <= 0) return const [];
  final items = inOrder.toList();
  final groups = {
    for (final c in items)
      if (c.coverKey != null) c.group,
  };
  final ids = <int>[];
  for (final c in items) {
    if (ids.length >= slots) break;
    final id = c.remoteTrackId;
    if (c.coverKey != null || id == null || !groups.add(c.group)) continue;
    ids.add(id);
  }
  return ids;
}

/// The art of an automatic cover: [keys] (local covers) first, then the plugin
/// songs [remotes] that fill the slots left; every picture is seeded with
/// [seed] (the collection's), so a missing file shows the same placeholder
/// whichever kind it was.
List<TrackArt> autoCoverArts({
  required List<String> keys,
  List<RemoteTrackInfo> remotes = const [],
  required String seed,
  int limit = 4,
}) => [
  for (final k in keys) TrackArt.local(coverKey: k, seed: seed),
  for (final r in remotes) TrackArt.remote(remoteCoverOfTrack(r), seed: seed),
].take(limit).toList();

/// The automatic cover of [tracks] (in cover order): the first [candidateLimit]
/// songs that have a local cover or a remote one are grouped by album, local
/// covers are picked by [pickAutoCoverKeys], and plugin songs fill the slots
/// left ([pickAutoRemoteIds]). Every picture carries [seed].
List<TrackArt> autoCoverArtsOfTracks(
  Iterable<TrackInfo> tracks, {
  required String seed,
  int? candidateLimit,
}) {
  var candidates = [
    for (final t in tracks)
      if (t.coverKey != null ||
          (t.status == TrackAvailability.remote && t.remote?.coverUrl != null))
        (
          group: t.albumKey == null
              ? 't${t.id.value}'
              : '${t.albumKey!.artistKey}|${t.albumKey!.titleKey}',
          coverKey: t.coverKey,
          remoteTrackId: t.coverKey == null ? t.id.value : null,
        ),
  ];
  if (candidateLimit != null) {
    candidates = candidates.take(candidateLimit).toList();
  }
  final keys = pickAutoCoverKeys(
    candidates.map((c) => (group: c.group, coverKey: c.coverKey)),
  );
  final byId = {for (final t in tracks) t.id.value: t};
  return autoCoverArts(
    keys: keys,
    remotes: [
      for (final id in pickAutoRemoteIds(candidates, localCount: keys.length))
        ?byId[id]?.remote,
    ],
    seed: seed,
  );
}
