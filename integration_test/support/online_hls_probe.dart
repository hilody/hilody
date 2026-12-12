import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/domain/playback_views.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/state/player_controller.dart';

import 'online_hls_harness.dart';
import 'online_hls_reads.dart';

export 'online_hls_reads.dart';

/// Position, entry and notices of the controller, for the waits of a test.
class PlayProbe {
  PlayProbe(this.h) : controller = h.c.read(playerControllerProvider) {
    final subs = [
      controller.position.listen((p) => lastPos = p),
      controller.notices.listen(notices.add),
    ];
    addTearDown(() async {
      for (final s in subs) {
        await s.cancel();
      }
    });
  }

  final HlsHarness h;
  final PlayerController controller;
  PlaybackPosition? lastPos;
  final notices = <PlaybackNotice>[];

  Duration pos() => lastPos?.position ?? Duration.zero;
  Object? entry() => h.c.read(nowPlayingProvider).value?.entryId;
  Object? track() => h.c.read(nowPlayingProvider).value?.trackId;

  /// The current entry (not [notEntry]) has played to [atLeast].
  bool sounding(Object? notEntry, Duration atLeast) {
    final e = entry();
    return e != null &&
        e != notEntry &&
        lastPos?.entryId == e &&
        pos() >= atLeast;
  }

  /// Waits for the current entry (not [notEntry]) to have played [atLeast].
  /// The failure message is built when the wait times out, so it holds the
  /// position, track and notices at that moment, not at the start.
  Future<void> waitSound(
    Object? notEntry,
    Duration atLeast,
    String what, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    try {
      await h.app.pumpUntil(
        () => sounding(notEntry, atLeast),
        what: what,
        timeout: timeout,
      );
    } on TestFailure catch (e) {
      throw TestFailure(
        '${e.message} [pos=${pos()} track=${track()} '
        'notices=${notices.map((n) => n.runtimeType).toList()}]',
      );
    }
  }

  /// Measures the hand-over from the current entry A to the next one, after
  /// the caller seeked A near its end: A's last observed `time-pos` and its
  /// [duration] (read by the caller before the seek: after it the property may
  /// already be B's or unset), then the wall time from that last observation
  /// to B's first moving `time-pos` (also kept: that position,
  /// [HandOver.bFirst]). Polls every 20 ms. See [HandOver] for what that wall
  /// time holds besides the hand-over itself.
  Future<HandOver> measureHandOver({required double duration}) async {
    final a = entry();
    final clock = Stopwatch()..start();
    var aLast = 0.0;
    var aLastAt = 0;
    int? bAt;
    var bFirst = 0.0;
    await h.app.pumpUntil(
      () async {
        // Stamped before the read: A's position is at most this old, so the
        // read's own latency never shortens the measured gap.
        final at = clock.elapsedMilliseconds;
        final tp = await h.number('time-pos');
        if (entry() == a) {
          if (tp != null) {
            aLast = tp;
            aLastAt = at;
          }
          return false;
        }
        if (tp != null && tp > 0.05) {
          bAt = clock.elapsedMilliseconds;
          bFirst = tp;
        }
        return bAt != null;
      },
      what: 'the next entry to move after the hand-over',
      timeout: const Duration(seconds: 90),
      step: const Duration(milliseconds: 20),
    );
    return HandOver(
      aLast: aLast,
      aDuration: duration,
      gapMs: bAt! - aLastAt,
      bFirst: bFirst,
    );
  }

  /// Waits until mpv has loaded the current entry and is playing it: a
  /// duration is known and `time-pos` is above 0. After switching entries,
  /// pass the `path` read before the switch as [changedFrom]: the properties
  /// of the previous file linger until mpv loads the next one.
  Future<void> waitLoaded({String? changedFrom}) => h.app.pumpUntil(
    () async =>
        (changedFrom == null || await h.text('path') != changedFrom) &&
        ((await h.number('duration')) ?? 0) > 0 &&
        ((await h.number('time-pos')) ?? 0) > 0,
    what: 'the entry loaded and playing [pos=${pos()}]',
    timeout: const Duration(seconds: 60),
  );

  /// Seeks the way a user does (while playing, sent once, never resent) and
  /// measures the landing the way the spike did: the first `time-pos` mpv
  /// reports once `seeking` is `no` and the position is near [target]. The
  /// entry is loaded first, so the number is a landing and not the load; a
  /// seek sent while the song opens is ignored by the player and has its own
  /// step (`seekBeforeLoad`). [ms] is the time until that first position.
  Future<({double timePos, int ms})> seekSettled(Duration target) async {
    final want = target.inMilliseconds / 1000;
    await waitLoaded();
    final clock = Stopwatch()..start();
    await controller.seek(target);
    // mpv sets `seeking` a moment after the command: do not read it first.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    var landed = -1.0;
    var previousPoll = clock.elapsedMilliseconds;
    var sincePrevious = 0;
    var readMs = 0;
    await h.app.pumpUntil(
      () async {
        final started = clock.elapsedMilliseconds;
        sincePrevious = started - previousPoll;
        previousPoll = started;
        if (await h.text('seeking') != 'no') return false;
        final t = await h.number('time-pos');
        readMs = clock.elapsedMilliseconds - started;
        if (t == null || (t - want).abs() > 2) return false;
        landed = t;
        return true;
      },
      what: 'time-pos near $want s once mpv stopped seeking',
      timeout: const Duration(seconds: 60),
      step: const Duration(milliseconds: 20),
    );
    final ms = clock.elapsedMilliseconds;
    h.note(
      'seek to $want s: first position after seeking=no $landed '
      '(error ${(landed - want).toStringAsFixed(3)} s; '
      'ms since the previous poll $sincePrevious, the read itself $readMs; '
      'current-ao=${await h.text('current-ao')}, '
      'ao-null-buffer=${await h.text('options/ao-null-buffer')}, '
      'audio-pts=${await h.text('audio-pts')})',
    );
    return (timePos: landed, ms: ms);
  }
}
