import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/match/play_candidate.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';

import 'match_fakes.dart';

/// Answers each lookup at once, by the song's own id. [hold] lets the test
/// answer a song by hand instead, through [lookups].
class SongMatcher extends FakeMatcher {
  SongMatcher([PlayMatchResult Function(String itemId)? answer])
    : answer = answer ?? ((id) => Matched(trackOf(id)));

  PlayMatchResult Function(String itemId) answer;
  bool Function(String itemId) hold = (_) => false;

  /// Every song asked, and how it was asked.
  final songs = <({String id, bool background, bool keep})>[];

  List<String> get ids => [for (final a in songs) a.id];

  /// The track a song named `…<n>` matches.
  static TrackId trackOf(String itemId) =>
      TrackId(1000 + int.parse(itemId.replaceAll(RegExp('[^0-9]'), '')));

  @override
  Future<PlayMatchResult> match(
    PlayKey key,
    WantedSong wanted, {
    required List<String> sources,
    bool background = false,
    bool fresh = false,
    bool keep = false,
    RunCancel? cancel,
  }) {
    songs.add((id: key.itemId, background: background, keep: keep));
    if (hold(key.itemId)) {
      return super.match(key, wanted, sources: sources, cancel: cancel);
    }
    return Future.value(answer(key.itemId));
  }
}
