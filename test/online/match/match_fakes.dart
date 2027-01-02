import 'dart:async';

import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/data/match/play_matcher.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/match/play_candidate.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/domain/source/source_list.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';

/// One `match` call, answered by the test.
class Lookup {
  Lookup(this.key, this.sources, this.cancel);

  final PlayKey key;
  final List<String> sources;
  final RunCancel? cancel;
  final _answer = Completer<PlayMatchResult>();

  bool get cancelled => cancel?.isCancelled ?? false;

  void answer(PlayMatchResult result) => _answer.complete(result);
}

typedef SourceAnswer = ({
  List<PlayMatch<PlayVersion>> versions,
  OnlineFailure? failure,
});

/// A matcher whose every answer the test gives; it ignores cancellation, as
/// an answer already on its way would.
class FakeMatcher implements PlayMatcher {
  final lookups = <Lookup>[];
  final chosen = <PlayVersion>[];
  final chosenKeys = <PlayKey>[];
  Object? chooseError;

  /// Holds the write of a pick until completed.
  Completer<void>? chooseGate;

  var library = <PlayMatch<PlayVersion>>[];
  final libraryQueries = <String?>[];

  /// `(installId, the user's words)` of every source asked.
  final asked = <(String, String?)>[];
  final cancels = <RunCancel?>[];

  /// An install without an entry hangs until [late] answers it.
  final answers = <String, SourceAnswer>{};
  final late = <String, Completer<SourceAnswer>>{};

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
    final lookup = Lookup(key, sources, cancel);
    lookups.add(lookup);
    return lookup._answer.future;
  }

  @override
  Future<TrackId?> choose(
    PlayKey key,
    PlayVersion version, {
    RunCancel? cancel,
  }) async {
    await chooseGate?.future;
    if (chooseError case final error?) throw error;
    chosen.add(version);
    chosenKeys.add(key);
    return const TrackId(9);
  }

  @override
  Future<List<PlayMatch<PlayVersion>>> libraryVersions(
    WantedSong wanted, {
    String? query,
  }) async {
    libraryQueries.add(query);
    return library;
  }

  @override
  Future<SourceAnswer> versionsFrom(
    String installId,
    WantedSong wanted, {
    String? query,
    RunCancel? cancel,
  }) {
    asked.add((installId, query));
    cancels.add(cancel);
    final answer = answers[installId];
    return answer == null
        ? (late[installId] = Completer<SourceAnswer>()).future
        : Future.value(answer);
  }
}

const wantedSong = WantedSong(
  title: 'Hello',
  artist: 'Adele',
  durationMs: 200000,
);

/// The online song of [found] as the Library holds it once saved: its row [id],
/// judged [sure] or not on the Library's own words.
PlayMatch<PlayVersion> saved(
  PlayMatch<PlayVersion> found, {
  int id = 3,
  bool sure = true,
}) {
  final SourceVersion(:installId, :card) = found.item as SourceVersion;
  return PlayMatch<PlayVersion>(
    LibraryVersion(
      TrackInfo(
        id: TrackId(id),
        title: card.title,
        artist: card.artist,
        durationMs: card.duration?.inMilliseconds,
        status: TrackAvailability.remote,
        relPath: card.id,
        remote: RemoteTrackInfo(
          sourceId: 1,
          installId: installId,
          locator: card.id,
        ),
      ),
    ),
    sure: sure,
    sameSong: true,
    match: found.match,
  );
}

/// A version of [wantedSong] on [installId], judged as the app judges it.
PlayMatch<PlayVersion> version(
  String installId,
  String title, {
  int ms = 200000,
  String artist = 'Adele',
}) => rankPlayVersions<PlayVersion>(wantedSong, [
  SourceVersion(
    installId,
    OnlineCard(
      kind: OnlineCardKind.track,
      id: '$installId-$title',
      title: title,
      artist: artist,
      duration: Duration(milliseconds: ms),
    ),
  ),
], (v) => v.listing).single;

SourceRowData playingRow(String installId) => SourceRowData(
  installId: installId,
  name: installId,
  capabilities: null,
  locked: false,
  pinned: false,
  usedAt: null,
  isCurrent: false,
  broken: false,
);
