import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../library/state/play/play_requests.dart';
import '../../../media/domain/play_context.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/state/sleep_timer_provider.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../data/match/play_matcher.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/match/play_candidate.dart';
import '../../domain/match/play_result.dart';
import '../../domain/tracks/online_play_context.dart';
import 'match_states.dart';

final _log = Logger('online.match');

/// A song of a view-only source, in the words of that source.
typedef MatchSong = ({PlayKey key, WantedSong wanted});

/// Songs kept ready after the playing one.
const feedAhead = 3;

/// Songs in a row with no version after which a list gives up.
const feedGiveUpAfter = 5;

/// What the user is told while a list is fed, from any page.
sealed class FeedNotice {
  const FeedNotice();
}

/// [count] songs in a row were left out. [unsure] is set for a single one the
/// user can choose a version of.
final class FeedSkipped extends FeedNotice {
  const FeedSkipped(this.count, {this.unsure});

  final int count;
  final MatchSong? unsure;
}

/// [feedGiveUpAfter] songs in a row had no version.
final class FeedStopped extends FeedNotice {
  const FeedStopped();
}

final class FeedOffline extends FeedNotice {
  const FeedOffline();
}

final class FeedNoPlayer extends FeedNotice {
  const FeedNoPlayer();
}

/// Plays a list of view-only songs: a queue holds real tracks only, so the
/// songs are looked up one at a time, a few ahead of the playing one, and
/// appended to the queue the list started. It never starts playback after the
/// first song, and outlives the page.
class ListFeeder {
  ListFeeder(this._ref);

  final Ref _ref;
  final _notices = StreamController<FeedNotice>.broadcast();
  final _running = <_Feed>{};

  /// The list that appends to the queue; null when there is none.
  _Feed? _current;

  Stream<FeedNotice> get notices => _notices.stream;

  /// Whether a song is still to come for the queue being played.
  bool get waiting {
    final feed = _current;
    return feed != null &&
        !feed.stopped &&
        feed.at < feed.songs.length &&
        _owns(feed) &&
        !_heldBySleep;
  }

  /// After a tap played its song as the queue of [owner]: [rest] follows.
  void follow(PlayContext owner, List<MatchSong> rest) {
    if (rest.isEmpty) return;
    unawaited(_run(_Feed(rest, owner)..started = true));
  }

  /// Play all (or, with [shuffle], an already shuffled list): the first of
  /// [songs] that has a version starts the queue. Done when it started, or
  /// when it will not.
  Future<MatchOutcome> playAll(
    List<MatchSong> songs, {
    required String sourceName,
    OnlinePlayPage? page,
    bool shuffle = false,
  }) {
    final requests = _ref.read(playRequestsProvider.notifier);
    final untouched = playerUntouched(_ref.container);
    // reuse-ok: play-request: contract site: number in the synchronous part, isNewest right before playTracks
    final request = requests.begin();
    final feed = _Feed(
      songs,
      onlinePlayContext(sourceName, page: page),
      shuffle: shuffle,
      newest: () => requests.isNewest(request) && untouched(),
    );
    unawaited(_run(feed));
    return feed.first.future;
  }

  void dispose() {
    for (final feed in _running) {
      feed.stop();
    }
    unawaited(_notices.close());
  }

  bool get _heldBySleep =>
      _ref.read(sleepTimerProvider).mode == SleepTimerMode.endOfQueue;

  bool _owns(_Feed feed) {
    final queue = _ref.read(playQueueProvider);
    return identical(queue.context(), feed.owner) &&
        queue.state().items.isNotEmpty;
  }

  void _tell(FeedNotice notice) {
    if (!_notices.isClosed) _notices.add(notice);
  }

  Future<void> _run(_Feed feed) async {
    _running.add(feed);
    final subs = <void Function()>[];
    try {
      if (feed.started) {
        if (!_owns(feed)) return;
        _adopt(feed);
        _watch(feed, subs);
      } else {
        // Until the first song plays, anything newer gives the list up.
        void check() {
          if (!feed.started && !feed.newest()) feed.stop();
        }

        // The container's: a provider nobody listens to has its own paused.
        subs.add(
          _ref.container.listen(playRequestsProvider, (_, _) => check()).close,
        );
        final overrules = _ref.read(playOverrulesProvider)..addListener(check);
        subs.add(() => overrules.removeListener(check));
      }
      while (!feed.stopped && feed.at < feed.songs.length) {
        await _room(feed);
        if (feed.stopped) return;
        if (!await _step(feed, subs)) return;
      }
      if (!feed.stopped) _flush(feed);
    } on Object catch (e) {
      _log.warning('feeding a list failed: ${e.runtimeType}');
      if (!feed.first.isCompleted) feed.first.complete(const MatchError());
    } finally {
      for (final close in subs) {
        close();
      }
      feed.stop();
      _running.remove(feed);
      if (identical(_current, feed)) _current = null;
      if (!feed.first.isCompleted) feed.first.complete(const MatchIgnored());
    }
  }

  void _adopt(_Feed feed) {
    _current?.stop();
    _current = feed;
  }

  /// Wakes the feed when its queue or the sleep timer changes.
  void _watch(_Feed feed, List<void Function()> subs) {
    final changes = _ref.read(playQueueProvider).changes().listen((_) {
      if (!_owns(feed)) feed.stop();
      feed.poke();
    });
    subs.add(() => unawaited(changes.cancel()));
    subs.add(
      _ref.container
          .listen(
            sleepTimerProvider.select((s) => s.mode),
            (_, _) => feed.poke(),
          )
          .close,
    );
  }

  /// Waits until the queue wants another song; stops a feed whose queue is
  /// gone. Nothing to wait for before the first song.
  Future<void> _room(_Feed feed) async {
    while (feed.started && !feed.stopped) {
      if (!_owns(feed)) return feed.stop();
      final queue = _ref.read(playQueueProvider).state();
      final ahead = queue.items.length - 1 - (queue.current ?? 0);
      // A sleep timer set to the end of the queue ends the queue the user
      // sees, so nothing is added while it runs.
      if (ahead < feedAhead && !_heldBySleep) return;
      await feed.woken();
    }
  }

  /// Looks up the next song and does with it what its answer asks. False ends
  /// the list.
  Future<bool> _step(_Feed feed, List<void Function()> subs) async {
    final song = feed.songs[feed.at];
    final sources = await loadPlayingSources(_ref.container);
    if (feed.stopped) return false;
    PlayMatchResult result;
    try {
      result = await _ref
          .read(matchControllerProvider.notifier)
          .lookUp(
            song.key,
            song.wanted,
            sources: sources,
            background: feed.started,
            cancel: feed.cancel,
          );
    } on Object catch (e) {
      // One song that cannot be looked up is one more without a version.
      _log.warning('a lookup of a list failed: ${e.runtimeType}');
      result = const NotFound();
    }
    if (feed.stopped || !feed.started && !feed.newest()) return false;
    // A resting source may have the song the others do not: once the list
    // plays, it is waited for, once for each song: its quota may be gone for
    // the day. Before the first song nothing waits.
    final rest = feed.started && feed.rested != feed.at
        ? _restOf(result)
        : null;
    if (rest != null) {
      feed.rested = feed.at;
      await _rest(feed, rest);
      return true;
    }
    switch (result) {
      case Matched(:final track):
        _ref.read(startedSongsProvider)[track] = song;
        final commands = _ref.read(playbackCommandsProvider);
        if (!feed.started) {
          if (!feed.newest()) return false;
          // From here the list has its song: a pause keeps the rest coming.
          feed.started = true;
          // reuse-ok: play-start: the first song of a view-only list, right after its check
          final started = await commands.playTracks(
            [track],
            shuffle: feed.shuffle,
            context: feed.owner,
          );
          feed.first.complete(MatchPlayed(started));
          if (!started) return false;
          _adopt(feed);
          _watch(feed, subs);
        } else {
          // The timer may have been set while the song was looked up.
          await _room(feed);
          if (feed.stopped) return false;
          if (!await commands.appendTo(feed.owner, [track])) return false;
        }
        feed.at++;
        _flush(feed);
      case Unsure() || NotFound():
        feed.skipped.add((song: song, unsure: result is Unsure));
        feed.at++;
        if (feed.skipped.length >= feedGiveUpAfter) {
          _tell(const FeedStopped());
          return false;
        }
      case RateLimited(:final until):
        // Music must not start by itself a rest after the press.
        if (!feed.started) {
          feed.first.complete(const MatchError());
          return false;
        }
        // The same song again once the rest is over; not counted.
        await _rest(feed, until);
      case Offline():
        _end(feed, const MatchOffline(), const FeedOffline());
        return false;
      case NoPlayer():
        _end(feed, const MatchNoPlayer(), const FeedNoPlayer());
        return false;
      case MatchAbandoned():
        return false;
    }
    return true;
  }

  /// When the first source resting behind a "not sure" or "not found" is back;
  /// null when none rests.
  DateTime? _restOf(PlayMatchResult result) {
    if (result is! Unsure && result is! NotFound) return null;
    final rests = <DateTime>[
      for (final f in result.failed.values)
        if (f.kind == OnlineFailureKind.rateLimited ||
            f.kind == OnlineFailureKind.paused)
          ?f.until,
    ]..sort();
    return rests.isEmpty ? null : rests.first;
  }

  /// A list that cannot go on: the one who pressed play is told by its own
  /// screen, a running list by a notice.
  void _end(_Feed feed, MatchOutcome outcome, FeedNotice notice) {
    if (feed.first.isCompleted || feed.started) {
      _tell(notice);
    } else {
      feed.first.complete(outcome);
    }
  }

  Future<void> _rest(_Feed feed, DateTime until) async {
    var wait = until.difference(DateTime.now());
    if (wait < backgroundGap) wait = backgroundGap;
    final over = Completer<void>();
    void finish() {
      if (!over.isCompleted) over.complete();
    }

    final timer = Timer(wait, finish);
    final unlink = feed.cancel.listen(finish);
    await over.future;
    timer.cancel();
    unlink();
  }

  void _flush(_Feed feed) {
    final skipped = feed.skipped;
    if (skipped.isEmpty) return;
    final only = skipped.length == 1 && skipped.single.unsure;
    _tell(
      FeedSkipped(skipped.length, unsure: only ? skipped.single.song : null),
    );
    skipped.clear();
  }
}

/// One list being played.
class _Feed {
  _Feed(this.songs, this.owner, {this.shuffle = false, bool Function()? newest})
    : newest = newest ?? (() => true);

  final List<MatchSong> songs;

  /// The queue it appends to, told by identity.
  final PlayContext owner;
  final bool shuffle;

  /// Asked before the first song plays.
  final bool Function() newest;

  /// How the one who pressed play is answered.
  final first = Completer<MatchOutcome>();
  final cancel = RunCancel();

  /// The next song of [songs].
  var at = 0;

  /// The song a resting source was waited for already.
  int? rested;
  var started = false;

  /// The songs left out since the last one that played.
  final skipped = <({MatchSong song, bool unsure})>[];

  Completer<void>? _wake;

  bool get stopped => cancel.isCancelled;

  void stop() {
    cancel.cancel();
    poke();
  }

  Future<void> woken() => (_wake = Completer<void>()).future;

  void poke() {
    final wake = _wake;
    _wake = null;
    wake?.complete();
  }
}

final listFeederProvider = Provider<ListFeeder>((ref) {
  final feeder = ListFeeder(ref);
  ref.onDispose(feeder.dispose);
  return feeder;
});
