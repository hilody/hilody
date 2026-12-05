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
