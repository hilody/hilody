import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';

import '../../test/online/proxy/hls/support/fmp4_builder.dart';
import '../../test/online/proxy/hls/support/hls_fixtures.dart' show mediaText;
import 'online_hls_aes_steps.dart';
import 'online_hls_early_steps.dart';
import 'online_hls_expiry_steps.dart';
import 'online_hls_far_seek.dart';
import 'online_hls_fixture.dart';
import 'online_hls_harness.dart';
import 'online_hls_probe.dart';

final _short = hlsLength(20);
final _mix = hlsLength(371);

/// Hermetic HLS playback on the real engine: fake SoundCloud-shaped streams
/// from an https origin on loopback, a fake plugin runner. Steps 1-6 of the
/// phase; every `[online-hls-it]` line is for the report.
Future<void> hlsHermetic(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1400, 900);
  addTearDown(tester.view.reset);

  final origin = await HlsOrigin.start();
  addTearDown(origin.close);
  origin
    ..addTrack('t20', 20)
    ..addTrack('t2', 20)
    ..addTrack('mix', 371)
    ..addTrack('st', 20)
    ..addTrack('sk', 20)
    ..addTrack('exp', 20)
    ..addTrack('exp-2', 20)
    ..addTrack('var', 20)
    ..addTrack('var-2', 19)
    ..addTrack(
      'bad5',
      20,
      segment: (k) => k == 5
          ? Uint8List.fromList(utf8.encode(mediaText(segments: 3)))
          : hlsSegment(k),
    )
    ..addTrack(
      'poly',
      20,
      segment: (k) => k == 5
          ? buildSegment(
              tfdt: k * hlsSegmentTicks,
              extra: [box('free', List.filled(32, 0))],
            )
          : hlsSegment(k),
    );
  registerEncryptedTracks(origin);
  final h = await HlsHarness.start(tester, origin: origin);
  final probe = PlayProbe(h);
  final install = await h.installFakePlugin('hls');
  final ids = await seedRemote(h, install, {
    't20': (title: 'Shape of You', length: _short),
    't2': (title: 'Blinding Lights', length: _short),
    'mix': (title: 'Levitating', length: _mix),
    'st': (title: 'Peaches', length: _short),
    'sk': (title: 'Save Your Tears', length: _short),
    'exp': (title: 'As It Was', length: _short),
    'var': (title: 'Bad Habits', length: _short),
    'bad5': (title: 'Starboy', length: _short),
    'poly': (title: 'Watermelon Sugar', length: _short),
    'enc': (title: 'Encrypted Derived', length: _short),
    'encx': (title: 'Encrypted Explicit', length: _short),
    'encbad': (title: 'Encrypted Wrong Key', length: _short),
  });
  final commands = h.c.read(playbackCommandsProvider);
  const songs = PlayContext(PlayContextKind.songs);
  // Returns when mpv has loaded the new first entry (its path changed), so
  // the next step never reads the previous track's position or duration.
  Future<void> play(List<String> locators) async {
    final before = await h.text('path');
    await commands
        .playTracks([for (final l in locators) ids[l]!], context: songs)
        .timeout(const Duration(seconds: 30));
    await probe.waitLoaded(changedFrom: before);
  }

  bool playing(String l) => probe.track() == ids[l];
  Future<void> playsFor(String l, Duration atLeast) => h.app.pumpUntil(
    () => playing(l) && probe.sounding(null, atLeast),
    what: '$l to play for $atLeast [pos=${probe.pos()} now=${probe.track()}]',
  );
  Duration seconds(num s) => Duration(milliseconds: (s * 1000).round());

  // ---- 1. open and play ----
  final tapped = Stopwatch()..start();
  await play(['t20', 't2']);
  await playsFor('t20', const Duration(milliseconds: 300));
  final firstSoundMs = tapped.elapsedMilliseconds;
  await playsFor('t20', const Duration(seconds: 3));
  final pins = h.hooks.firstWhere(
    (r) => (r['path'] ?? '').endsWith('/t20'),
    orElse: () => const {},
  );
  expect(pins['file-local-options/demuxer-lavf-format'], 'mov');
  expect(
    pins['file-local-options/demuxer-lavf-o'],
    allOf(contains('protocol_whitelist'), contains('none')),
  );
  expect(await h.text('file-format'), contains('mov'));
  final duration = await h.number('duration');
  // mpv reports the demuxed length: the sum of the frames. One AAC frame
  // (23 ms) plus mpv's rounding of a 200 s duration stays under 50 ms.
  expect(duration, closeTo(_short.inMicroseconds / 1e6, 0.05));
  final paths = [for (final x in origin.hits) x.path];
  expect(paths.take(2), ['/t20/media.m3u8', '/t20/init.mp4']);
  h.note(
    'step 1: tap -> sound $firstSoundMs ms; duration $duration s; '
    'file-format ${await h.text('file-format')}; first requests ${paths.take(4)}',
  );
  h.note('step 1: timing ${h.timingTable()}');
  for (final l in h.logs.where((l) => l.contains('hls uri raw-equal'))) {
    h.note('step 1: $l');
  }

  // ---- 2. seek inside the short track ----
  final inside = await probe.seekSettled(seconds(70));
  await expectLanded(h, inside.timePos, 70);
  h.note(
    'step 2: seek to 70 s -> time-pos ${inside.timePos} in ${inside.ms} ms',
  );

  // ---- 3. far seeks on the 371-segment mix ----
  await play(['mix']);
  await playsFor('mix', const Duration(seconds: 3));
  for (final target in [3000, 600, 1800]) {
    await farSeek(h, probe, origin, 'mix', target);
  }

  // ---- 4. gapless between two HLS tracks ----
  await play(['t20', 't2']);
  await playsFor('t20', const Duration(seconds: 2));
  await probe.waitLoaded();
  final lengthA = (await h.number('duration')) ?? 0;
  await probe.controller.seek(_short - const Duration(seconds: 3));
  final handOver = await probe.measureHandOver(duration: lengthA);
  h.note('step 4: hand-over: $handOver');
  expectGapless(handOver);
  expect(probe.track(), ids['t2'], reason: 'the second track did not follow');

  // ---- 5. crafted segments refuse the track ----
  for (final bad in ['bad5', 'poly']) {
    final cutsBefore = h.cuts.length;
    final failedBefore = probe.notices.whereType<TrackFailed>().length;
    await play([bad, 't2']);
    // The last position while the crafted entry is current: where it ended.
    var lastPos = Duration.zero;
    await h.app.pumpUntil(
      () {
        if (playing(bad)) lastPos = probe.pos();
        return playing('t2') && probe.sounding(null, Duration.zero);
      },
      what: '$bad to end early and t2 to start [last=$lastPos]',
      timeout: const Duration(seconds: 240),
    );
    expect(h.cuts.length, greaterThan(cutsBefore), reason: 'no cut for $bad');
    final failure = await h.spy.failureOf(h.spy.of(bad).last.uri);
    expect(failure?.code, 'bad-answer', reason: bad);
    expect(failure?.kind, RemoteFailureKind.track, reason: bad);
    // Slot 5 starts at 50 s: playback stops where the crafted slot begins.
    // Slot 5 starts at 5 x 10.0078 s.
    expect(
      lastPos.inMilliseconds / 1000,
      closeTo(5 * hlsSegmentSeconds, 3),
      reason: bad,
    );
    h.note(
      'step 5: $bad ended at ${lastPos.inMilliseconds / 1000} s -> '
      '${failure?.code}; the next entry plays; notices '
      '${probe.notices.map((n) => n.runtimeType).toSet()}',
    );
    expect(
      probe.notices.whereType<TrackFailed>().length,
      failedBefore + 1,
      reason: '$bad: a cut segment shows one TrackFailed, not a quiet end',
    );
    expect(probe.notices.whereType<TrackSkipped>(), isEmpty);
  }
  expect(origin.unknown, isEmpty, reason: 'requests outside the known paths');
  h.note('step 5: requests outside the known paths: ${origin.unknown.length}');

  // ---- 5a / 5b. a stale cached answer; a seek while opening is ignored ----
  await staleCachedAnswer(h, probe, origin, ids, play);
  await seekBeforeLoad(h, probe, origin, ids);

  // ---- 5c / 5d. a link that expires; a refresh that finds another layout ----
  await linkExpires(h, probe, origin, ids, play);
  await layoutChanges(h, probe, origin, ids, play);

  // ---- 8. AES-128 encrypted streams ----
  await encryptedStreams(h, probe, origin, ids, play);

  // ---- 6. log hygiene ----
  await probe.controller.pause();
  checkLogHygiene(h, secretKeys: aesTestKeys);
}
