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

  Future<void> waitSound(
    Object? notEntry,
    Duration atLeast,
    String what, {
    Duration timeout = const Duration(seconds: 60),
  }) => h.app.pumpUntil(
    () => sounding(notEntry, atLeast),
    what: '$what [pos=${pos()} track=${track()} notices=${notices.length}]',
    timeout: timeout,
  );

  /// Measures the hand-over from the current entry A to the next one, after
  /// the caller seeked A near its end: A's last observed `time-pos` and its
  /// [duration] (read by the caller before the seek: after it the property may
  /// already be B's or unset) (the tail A did not play), then the wall time from that last
  /// observation to B's first moving `time-pos`. Polls every 20 ms.
  Future<HandOver> measureHandOver({required double duration}) async {
    final a = entry();
    final clock = Stopwatch()..start();
    var aLast = 0.0;
    var aLastAt = 0;
    int? bAt;
    await h.app.pumpUntil(
      () async {
        final tp = await h.number('time-pos');
        if (entry() == a) {
          if (tp != null) {
            aLast = tp;
            aLastAt = clock.elapsedMilliseconds;
          }
          return false;
        }
        if (tp != null && tp > 0.05) bAt = clock.elapsedMilliseconds;
        return bAt != null;
      },
      what: 'the next entry to move after the hand-over',
      timeout: const Duration(seconds: 90),
      step: const Duration(milliseconds: 20),
    );
    return HandOver(aLast: aLast, aDuration: duration, gapMs: bAt! - aLastAt);
  }

  /// Waits until mpv has loaded the current entry and is playing it: a
  /// duration is known and `time-pos` is above 0 (a seek sent earlier is
  /// refused by mpv with "error running command"). After switching entries,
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

  Future<void> _untilNear(double want, Duration timeout) => h.app.pumpUntil(
    () async {
      final t = await h.number('time-pos');
      return t != null && t > want - 2 && t < want + 2;
    },
    what: 'time-pos near $want s',
    timeout: timeout,
  );

  /// Pauses, seeks to [target], waits until mpv's `time-pos` is near it and
  /// settled, reads it, resumes. [ms] is the time until `time-pos` was near.
  /// The entry is loaded first; if the seek still does not land within 20 s
  /// (mpv refused the command) it is sent once more.
  Future<({double timePos, int ms})> seekSettled(Duration target) async {
    final want = target.inMilliseconds / 1000;
    await waitLoaded();
    await controller.pause();
    final clock = Stopwatch()..start();
    await controller.seek(target);
    try {
      await _untilNear(want, const Duration(seconds: 20));
    } on TestFailure {
      h.note('seek to $want s did not land in 20 s: sending it once more');
      await controller.seek(target);
      await _untilNear(want, const Duration(seconds: 60));
    }
    final ms = clock.elapsedMilliseconds;
    // As the spike measured: wait until mpv is no longer seeking or waiting
    // for data, then read `time-pos` twice 300 ms apart. Paused and settled,
    // both reads are equal; a difference means the engine was playing (or
    // still buffering), and the number is not a landing position.
    await h.app.pumpUntil(
      () async =>
          await h.text('seeking') == 'no' &&
          await h.text('paused-for-cache') == 'no',
      what: 'mpv to finish seeking',
      timeout: const Duration(seconds: 30),
    );
    final first = (await h.number('time-pos')) ?? -1;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final timePos = (await h.number('time-pos')) ?? -1;
    expect(
      timePos,
      closeTo(first, 0.001),
      reason:
          'seek to $want s: time-pos moved while paused '
          '(pause=${await h.text('pause')}): not a landing position',
    );
    h.note(
      'seek to $want s: first read $first, landed at $timePos '
      '(pause=${await h.text('pause')}, hr-seek=${await h.text('hr-seek')}, '
      'audio-pts=${await h.text('audio-pts')}, '
      'playback-time=${await h.text('playback-time')}, '
      'current-ao=${await h.text('current-ao')}, '
      'ao-null-buffer=${await h.text('options/ao-null-buffer')})',
    );
    await controller.play();
    return (timePos: timePos, ms: ms);
  }
}
