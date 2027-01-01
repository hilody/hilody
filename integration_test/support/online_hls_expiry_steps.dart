import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import 'online_hls_early_steps.dart' show hlsSoundFor;
import 'online_hls_fixture.dart';
import 'online_hls_harness.dart';
import 'online_hls_probe.dart';

/// The `stream` runs asked for [item], each as "was it `fresh`".
List<bool> _streamRuns(HlsHarness h, String item) => [
  for (final c in h.runner.calls)
    if (c.script == 'music.stream' && (c.input! as Map)['id'] == item)
      (c.input! as Map)['fresh'] == true,
];

/// From segment 8 on (80 s) the links of [item] are refused, as a signed link
/// is after its expiry; the plugin then answers the track [moved].
void _expireFrom8(HlsHarness h, HlsOrigin origin, String item, String moved) {
  h.movedItems[item] = moved;
  for (var k = 8; k < 20; k++) {
    origin.forbidden.add('/$item/seg/$k.m4s');
  }
}

/// A link that expires in the middle of a song: the refused segment makes
/// one more run of `stream` with `fresh`, the new links have the same layout,
/// and playback goes on through the change at 80 s with no notice.
Future<void> linkExpires(
  HlsHarness h,
  PlayProbe probe,
  HlsOrigin origin,
  Map<String, TrackId> ids,
  Future<void> Function(List<String> locators) play,
) async {
  _expireFrom8(h, origin, 'exp', 'exp-2');
  final notices = probe.notices.length;
  final cuts = h.cuts.length;
  await play(['exp', 't2']);
  await h.app.pumpUntil(
    () => probe.track() == ids['exp'] && probe.sounding(null, hlsSoundFor),
    what: 'exp to play [now=${probe.track()}]',
  );
  // The change of links at 80 s must be heard by the engine: land just
  // before it and play well past it.
  await probe.seekSettled(const Duration(seconds: 74));
  await h.app.pumpUntil(
    () =>
        probe.track() == ids['exp'] &&
        probe.sounding(null, const Duration(seconds: 86)),
    what: 'exp to play past the change of links [pos=${probe.pos()}]',
    timeout: const Duration(seconds: 90),
  );
  expect(_streamRuns(h, 'exp'), [false, true]);
  expect(origin.hitsOf('/exp-2/media.m3u8'), 1);
  final early = [
    for (var k = 0; k < 7; k++) origin.hitsOf('/exp-2/seg/$k.m4s'),
  ];
  expect(early.fold<int>(0, (a, b) => a + b), 0, reason: 'only slots >= 7');
  expect(
    probe.notices.skip(notices),
    isEmpty,
    reason: 'a renewed link shows nothing',
  );
  expect(await h.spy.failureOf(h.spy.of('exp').last.uri), isNull);
  expect(h.cuts.length, cuts, reason: 'no cut');
  h.note(
    'step 5c: the link expired at 80 s: stream runs ${_streamRuns(h, 'exp')}, '
    'played to ${probe.pos().inMilliseconds / 1000} s with no notice',
  );
}

/// A refresh that finds another layout: the song pauses with "source busy"
/// at the position, no track failure, and the retry plays on from the new
/// links (the plugin's cache answers them without `fresh`).
Future<void> layoutChanges(
  HlsHarness h,
  PlayProbe probe,
  HlsOrigin origin,
  Map<String, TrackId> ids,
  Future<void> Function(List<String> locators) play,
) async {
  _expireFrom8(h, origin, 'var', 'var-2');
  final notices = probe.notices.length;
  await play(['var', 't2']);
  await h.app.pumpUntil(
    () => probe.track() == ids['var'] && probe.sounding(null, hlsSoundFor),
    what: 'var to play [now=${probe.track()}]',
  );
  await probe.seekSettled(const Duration(seconds: 74));
  await h.app.pumpUntil(
    () => _streamRuns(h, 'var').length >= 2,
    what: 'the fresh run of var',
    timeout: const Duration(seconds: 90),
  );
  await h.app.pumpUntil(
    () => probe.notices.skip(notices).any((n) => n is PausedSourceBusy),
    what: 'the source busy notice [pos=${probe.pos()}]',
    timeout: const Duration(seconds: 90),
  );
  final fresh = probe.notices.skip(notices).toList();
  final noticeAt = probe.pos();
  expect(fresh.whereType<PausedSourceBusy>(), hasLength(1));
  expect(fresh.whereType<TrackFailed>(), isEmpty);
  expect(probe.track(), ids['var'], reason: 'the song is still current');
  expect(noticeAt.inMilliseconds / 1000, closeTo(80, 3));
  final failure = await h.spy.failureOf(h.spy.of('var').last.uri);
  expect(failure?.kind, RemoteFailureKind.busy);
  expect(failure?.code, 'size-changed');
  fresh.whereType<PausedSourceBusy>().single.retry();
  await h.app.pumpUntil(
    () =>
        probe.track() == ids['var'] &&
        probe.sounding(null, const Duration(seconds: 82)),
    what: 'the retry to play past 82 s [pos=${probe.pos()}]',
    timeout: const Duration(seconds: 90),
  );
  expect(_streamRuns(h, 'var'), [false, true, false]);
  expect(origin.hitsOf('/var-2/seg/8.m4s'), greaterThan(0));
  expect(await h.spy.failureOf(h.spy.of('var').last.uri), isNull);
  h.note(
    'step 5d: another layout: busy notice at '
    '${noticeAt.inMilliseconds / 1000} s, the retry played on from the '
    'new links; stream runs ${_streamRuns(h, 'var')}',
  );
}
