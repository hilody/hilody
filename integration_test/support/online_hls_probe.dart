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

  /// Pauses, seeks to [target], waits until mpv's `time-pos` is near it and
  /// settled, reads it, resumes. [ms] is the time until `time-pos` was near.
  Future<({double timePos, int ms})> seekSettled(Duration target) async {
    final want = target.inMilliseconds / 1000;
    await controller.pause();
    final clock = Stopwatch()..start();
    await controller.seek(target);
    await h.app.pumpUntil(
      () async =>
          ((await h.number('time-pos')) ?? -1e9) > want - 2 &&
          ((await h.number('time-pos')) ?? 1e9) < want + 2,
      what: 'time-pos near $want s',
      timeout: const Duration(seconds: 60),
    );
    final ms = clock.elapsedMilliseconds;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final timePos = (await h.number('time-pos')) ?? -1;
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
