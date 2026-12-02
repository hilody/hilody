import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_layout.dart';
import 'package:kanaru/src/online/data/proxy/proxy_paths.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/domain/playback_views.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/state/player_controller.dart';

import '../../test/online/tracks/tracks_test_support.dart';
import 'online_hls_harness.dart';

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
      what: 'the next entry to move [a last=$aLast of $duration]',
      timeout: const Duration(seconds: 90),
      step: const Duration(milliseconds: 20),
    );
    return HandOver(aLast: aLast, aDuration: duration, gapMs: bAt! - aLastAt);
  }

  /// Waits until mpv has loaded the current entry and is playing it: a
  /// duration is known and `time-pos` is above 0 (a seek sent earlier is
  /// refused by mpv with "error running command").
  Future<void> waitLoaded() => h.app.pumpUntil(
    () async =>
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
    if ((timePos - first).abs() > 0.001) {
      h.note(
        'seek to $want s: time-pos moved $first -> $timePos while "paused" '
        '(pause=${await h.text('pause')}): playing, not a landing position',
      );
    }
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

/// Seeds one remote row per id on [install]; returns their ids by locator.
Future<Map<String, TrackId>> seedRemote(
  HlsHarness h,
  String install,
  Map<String, ({String title, Duration length})> tracks,
) async {
  final writer = h.c.read(onlineTrackWriterProvider);
  final out = <String, TrackId>{};
  for (final e in tracks.entries) {
    out[e.key] = (await writer.upsertCards(install, [
      track(e.key, title: e.value.title, duration: e.value.length),
    ])).single;
  }
  return out;
}

/// What the harness reads from the engine and the proxy.
extension HlsReads on HlsHarness {
  /// The flat layout of the playthrough that served the latest open of
  /// [locator], or null (not HLS, or already ended).
  FlatLayout? layoutOf(String locator) {
    final uri = spy.of(locator).lastOrNull?.uri;
    final key = uri == null ? null : canonicalProxyUrl('$uri');
    return key == null ? null : spy.impl.playthroughs.lookup(key)?.hls?.layout;
  }

  /// An mpv number property, or null when it is not set yet.
  Future<double?> number(String name) async {
    try {
      return double.tryParse(await native!.getProperty(name));
    } on Object {
      return null;
    }
  }

  Future<String> text(String name) async {
    try {
      return await native!.getProperty(name);
    } on Object catch (e) {
      return '<${e.runtimeType}>';
    }
  }

  /// `seekable-ranges` of `demuxer-cache-state` in seconds, or null when mpv
  /// does not give them in a form this can read.
  Future<List<({double start, double end})>?> seekableRanges() async {
    try {
      final state = jsonDecode(
        await native!.getProperty('demuxer-cache-state'),
      );
      final ranges = (state as Map)['seekable-ranges'] as List;
      return [
        for (final r in ranges)
          (
            start: ((r as Map)['start'] as num).toDouble(),
            end: (r['end'] as num).toDouble(),
          ),
      ];
    } on Object {
      return null;
    }
  }

  /// The `hls timing` numbers for report tables: `step -> ms`, latest each.
  Map<String, int> timingTable() {
    final out = <String, int>{};
    for (final line in timings) {
      final m = RegExp(r'^hls timing (.*?) (\d+) ms').firstMatch(line);
      if (m != null) out[m.group(1)!] = int.parse(m.group(2)!);
    }
    return out;
  }
}

/// Checks where a settled, paused seek landed. The harness plays through the
/// `null` audio output, which holds a buffer (`ao-null-buffer`, 0.2 s by
/// default in mpv) that a paused `time-pos` does not include: a landing early
/// by up to that buffer is the output's reporting, not the stream. When mpv
/// does not tell the option, no slack is allowed. Late by more than
/// [late] or early by more than 0.1 s plus the buffer fails.
Future<void> expectLanded(
  HlsHarness h,
  double timePos,
  double want, {
  double late = 0.1,
}) async {
  final slack = double.tryParse(await h.text('options/ao-null-buffer')) ?? 0;
  final error = timePos - want;
  expect(
    error,
    inInclusiveRange(-(0.1 + slack), late),
    reason:
        'landed $timePos for $want (error $error, ao-null-buffer slack $slack)',
  );
}

/// What [PlayProbe.measureHandOver] saw. [tail] is the part of A's duration
/// that was never played: a tail near 0 with a gap near 0 is gapless; a long
/// tail means the flattened duration (sum of EXTINF) is longer than the audio.
class HandOver {
  const HandOver({
    required this.aLast,
    required this.aDuration,
    required this.gapMs,
  });

  final double aLast;
  final double aDuration;

  /// From A's last observed position to B's first moving position.
  final int gapMs;
  double get tail => aDuration - aLast;

  @override
  String toString() =>
      'A last time-pos $aLast of duration $aDuration (tail ${tail.toStringAsFixed(3)} s); '
      'gap A last position -> B first moving position $gapMs ms';
}
