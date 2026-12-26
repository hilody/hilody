import 'package:hilody/src/library/domain/search/ai_source_filter.dart';

/// Every song is of a source kept from the AI.
class BlocksAllAiSourceFilter implements AiSourceFilter {
  const BlocksAllAiSourceFilter();

  @override
  Future<Set<int>> blockedOf(List<int> ids) async => ids.toSet();

  @override
  Future<bool> anyBlocked() async => true;

  @override
  Future<Map<String, int>> blockedPlaylistCounts() async => const {};
}
