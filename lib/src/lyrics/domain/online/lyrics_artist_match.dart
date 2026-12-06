import '../../../library/domain/scan/artist_split.dart';
import '../../../media/domain/library_keys.dart';
import 'lyrics_artist_names.dart';
import 'lyrics_match_keys.dart';
import 'lyrics_match_similarity.dart';

/// Artist names that stand for "nobody in particular", after [foldArtist].
const _unknownArtists = {
  'unknown artist',
  'unknown',
  'various',
  'various artist',
  'various artists',
  'nhieu ca si',
  'va',
  'v a',
};

/// Names of this many code points or fewer (after folding) must be equal.
/// Stated explicitly even though `similarity` already scores such unequal
/// pairs 0 (`B` vs `BB`), so the rule survives a change of the threshold.
const _shortNameMax = 2;

/// Whether [artist] is a placeholder such as "Unknown Artist" or "Various
/// Artists", not a name.
bool isUnknownArtist(String artist) {
  final folded = foldArtist(artist);
  return _unknownArtists.contains(folded) ||
      _unknownArtists.contains(sortForm(artist));
}

bool _namesMatch(String mine, String theirs) {
  if (mine == theirs) return true;
  if (mine.runes.length <= _shortNameMax ||
      theirs.runes.length <= _shortNameMax) {
    return false;
  }
  return atLeast(similarity(mine, theirs), artistSimilarityMin);
}

/// Whether the library's artist tag [local] (and the track's [localArtists],
/// when it has them) and the record's artist string [remote] share a person:
/// the two strings are equal as wholes (`Earth, Wind & Fire`), or any name of
/// the local side equals or is [artistSimilarityMin] similar to any name of
/// the record. Both sides are cut the same way ([matchArtistNames] with the
/// user's [rules]). Placeholder names never count.
bool artistMatches(
  String? local,
  String remote, {
  List<String> localArtists = const [],
  ArtistSplitRules? rules,
}) {
  if (local == null) return false;
  final remoteFull = foldArtist(remote);
  final localFull = foldArtist(local);
  if (localFull.isEmpty || remoteFull.isEmpty) return false;
  if (!isUnknownArtist(local) && localFull == remoteFull) return true;
  final theirs = [
    for (final name in matchArtistNames(remote, rules: rules))
      if (!isUnknownArtist(name)) foldArtist(name),
  ]..removeWhere((n) => n.isEmpty);
  for (final source in [local, ...localArtists]) {
    for (final name in matchArtistNames(source, rules: rules)) {
      if (isUnknownArtist(name)) continue;
      final mine = foldArtist(name);
      if (mine.isEmpty) continue;
      if (theirs.any((t) => _namesMatch(mine, t))) return true;
    }
  }
  return false;
}

/// Whether the record [remote] is exactly the tag [local]: equal to the whole
/// tag after folding, or every real name of the tag (cut like
/// [artistMatches]) is one of the record's names after folding. The strict
/// form of [artistMatches], for a result that has no duration to back it up:
/// a record by one member of a band does not pass.
bool artistMatchesExactly(
  String? local,
  String remote, {
  ArtistSplitRules? rules,
}) {
  if (local == null || isUnknownArtist(local)) return false;
  final whole = foldArtist(local);
  if (whole.isEmpty) return false;
  if (foldArtist(remote) == whole) return true;
  final mine = {
    for (final name in matchArtistNames(local, rules: rules))
      if (!isUnknownArtist(name)) foldArtist(name),
  }..remove('');
  if (mine.isEmpty) return false;
  final theirs = {
    for (final name in matchArtistNames(remote, rules: rules)) foldArtist(name),
  };
  return mine.every(theirs.contains);
}
