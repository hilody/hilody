import '../conversation/parts.dart';
import '../tools/tool_env.dart';

/// Most rows one chip sends.
const int chipMaxRows = 200;

/// Reads that need library keys the tool ports do not take (album, artist,
/// genre, language keys and playlist uids). Implemented in `ai/data` on the
/// library's public APIs.
abstract interface class ChipScopePort {
  /// The id the model uses for the playlist with [uid]; null when it is gone
  /// or not writable.
  Future<int?> playlistModelId(String uid);

  /// The visible tracks of an album, artist, genre or language chip, in the
  /// library's order, with the count of all of them; null when it is gone.
  /// [ref] is the chip's key (`''` for "no language"). Throws [ChipNotForAi]
  /// when every track of it is kept from the AI.
  Future<({List<TrackRow> rows, int total})?> scopeTracks(
    ChipKind kind,
    String ref,
  );
}

/// Every song of a chip is of a source kept from the AI.
class ChipNotForAi implements Exception {
  const ChipNotForAi();
}
