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
