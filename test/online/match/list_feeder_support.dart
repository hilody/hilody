import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/match/play_candidate.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/match/list_feeder.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../playback/support/sleep_timer_harness.dart';
import 'match_fakes.dart';

/// A matcher that answers song `n` with track `n`, unless [scripted] says
/// otherwise; a song in [held] waits for the test.
class ScriptMatcher extends FakeMatcher {
  late List<TrackId> tracks;

  /// Taken once each, in order, before the default answer.
  final scripted = <int, List<PlayMatchResult>>{};
  final held = <int>{};
  final looked = <({int song, bool background})>[];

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
    final song = int.parse(key.itemId);
    looked.add((song: song, background: background));
    if (held.remove(song)) {
      return super.match(key, wanted, sources: sources, cancel: cancel);
    }
    final queued = scripted[song];
    if (queued != null && queued.isNotEmpty) {
      return Future.value(queued.removeAt(0));
    }
    return Future.value(Matched(tracks[song]));
  }
}

PlayMatchResult unsure() => Unsure([version('yt', 'Hello', ms: 260000)]);

MatchSong song(int i) =>
    (key: (installId: 'view', itemId: '$i'), wanted: wantedSong);

/// The feeder over a real player with a fake engine.
class FeedRig {
  FeedRig._(this.sleep, this.matcher);

  final SleepHarness sleep;
  final ScriptMatcher matcher;
  final notices = <FeedNotice>[];

  static Future<FeedRig> create({int tracks = 60}) async {
    final matcher = ScriptMatcher();
    final sleep = await SleepHarness.create(
      tracks: tracks,
      extra: [
        playMatcherProvider.overrideWithValue(matcher),
        playingSourcesProvider.overrideWithValue(AsyncData([playingRow('yt')])),
        remoteSourcesProvider.overrideWithValue(RemoteSources.unknown),
      ],
    );
    matcher.tracks = sleep.h.tracks;
    final rig = FeedRig._(sleep, matcher);
    rig.feeder.notices.listen(rig.notices.add);
    return rig;
  }

  ListFeeder get feeder => sleep.container.read(listFeederProvider);

  /// Song numbers of the queue, in play order.
  List<int> get queue => [
    for (final i in sleep.h.c.queueState.items)
      sleep.h.tracks.indexOf(i.trackId),
  ];

  List<int> get looked => [for (final l in matcher.looked) l.song];

  /// Play all of songs [from] to [to], without it.
  Future<MatchOutcome> playAll(
    int to, {
    int from = 0,
    bool shuffle = false,
  }) async {
    final outcome = feeder.playAll(
      [for (var i = from; i < to; i++) song(i)],
      sourceName: 'Apple Music',
      shuffle: shuffle,
    );
    await settle();
    return outcome;
  }

  /// Lets the feeder, the database and the player finish what they started.
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await pumpEventQueue();
      await sleep.h.c.settled();
    }
  }

  Future<void> next() async {
    await sleep.h.c.next();
    await settle();
  }

  Future<void> close() => sleep.close();
}
