/// What the sources kept from the AI hold, so that the places that do not read
/// through the AI's own lookup can leave it out too.
abstract interface class AiSourceFilter {
  /// The ids among [ids] whose track is of a source kept from the AI.
  Future<Set<int>> blockedOf(List<int> ids);

  /// Whether the library holds any such track.
  Future<bool> anyBlocked();

  /// How many of a playlist's counted songs are such tracks, by playlist uid;
  /// a playlist with none is left out.
  Future<Map<String, int>> blockedPlaylistCounts();
}

/// Nothing is kept from the AI.
class NoAiSourceFilter implements AiSourceFilter {
  const NoAiSourceFilter();

  @override
  Future<Set<int>> blockedOf(List<int> ids) async => const {};

  @override
  Future<bool> anyBlocked() async => false;

  @override
  Future<Map<String, int>> blockedPlaylistCounts() async => const {};
}

/// Ids asked about at a time by [allBlockedFromAi].
const _askedAtOnce = 500;

/// Whether there are songs in [ids] and every one is kept from the AI. Stops
/// at the first one that is not.
Future<bool> allBlockedFromAi(AiSourceFilter filter, List<int> ids) async {
  final unique = ids.toSet().toList();
  for (var i = 0; i < unique.length; i += _askedAtOnce) {
    final chunk = unique.skip(i).take(_askedAtOnce).toList();
    if ((await filter.blockedOf(chunk)).length < chunk.length) return false;
  }
  return unique.isNotEmpty;
}

/// The songs of a selection that "Ask AI" carries: [ids] without those kept
/// from the AI, so that these take no place when the chat cuts the list. All
/// of [ids] when every one is kept from it: the send then says why.
Future<List<int>> allowedForAi(AiSourceFilter filter, List<int> ids) async {
  final blocked = await filter.blockedOf(ids);
  if (blocked.isEmpty) return ids;
  final allowed = [
    for (final id in ids)
      if (!blocked.contains(id)) id,
  ];
  return allowed.isEmpty ? ids : allowed;
}
