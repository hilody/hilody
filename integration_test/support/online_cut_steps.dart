import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/domain/play_intent.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';

import 'online_proxy_fixture.dart';
import 'online_refresh_rig.dart';

Duration _at(double share) =>
    Duration(microseconds: (mainBodyLength.inMicroseconds * share).round());

Duration _gap(Duration a, Duration b) => (a - b).abs();

/// The network goes away in the middle of a track: the proxy cuts the body
/// with an offline record. The track is not skipped and not ended: playback
/// pauses on it at the cut with one notice, and Retry resumes near the cut.
Future<void> r6NetworkCut(RefreshRig r) async {
  final f = r.remotes['f']!;
  final next = TrackId(r.localIds['IT Sylt Tag']!);
  r.rules.failFresh.add('f');
  r.notices.clear();
  r.trackEnds.clear();
  await r.play([f, next]);
  await r.playsFor(f, const Duration(seconds: 1), 'F before the cut');
  // Armed only now: the player's probe and reopen are over, so the 403 (and
  // the failed fresh run) cut the body F plays from, not its open.
  r.rules.goodRequests['f'] = _requestsOf(r, 'f');
  await r.until(
    () => r.logs.any((l) => l.startsWith('online.proxy: cut ')),
    'the proxy to cut F',
  );
  final target = _at(0.5);
  await r.seek(target);
  await r.until(
    () => r.notices.whereType<PlaybackPaused>().isNotEmpty,
    'a pause notice at the network cut',
    timeout: const Duration(seconds: 90),
  );
  final paused = r.notices.whereType<PlaybackPaused>().toList();
  expect(paused, hasLength(1), reason: '${r.notices}');
  expect(paused.single, isA<PausedOffline>(), reason: r.diag());
  final controller = r.app.container.read(playerControllerProvider);
  expect(controller.intent, PlayIntent.paused);
  expect(r.nowId(), f, reason: 'the cut track is no longer current');
  expect(
    _gap(r.pos(), target),
    lessThanOrEqualTo(const Duration(seconds: 1)),
    reason: 'paused at ${r.pos()}, cut at $target',
  );
  expect(r.trackEnds, isEmpty, reason: '${r.trackEnds}');
  expect(r.notices.whereType<TrackFailed>(), isEmpty, reason: '${r.notices}');
  final failure = await r.bounded(
    r.world.spy.failureOf(r.urlOf('f')),
    'failureOf',
  );
  expect(failure?.kind, RemoteFailureKind.offline);
  // The network is back: Retry opens the same track at the cut.
  r.rules.failFresh.clear();
  (paused.single as PausedOffline).retry();
  await r.until(
    () => r.advancing(f, target - const Duration(seconds: 2)),
    'F to play again from the cut',
  );
  expect(
    r.pos(),
    greaterThanOrEqualTo(target - const Duration(seconds: 2)),
    reason: 'Retry restarted F at ${r.pos()}',
  );
  expect(r.trackEnds, isEmpty, reason: '${r.trackEnds}');
  r.note(
    'R6: paused at ${r.pos()} (cut at $target) with ${paused.single.runtimeType}, '
    'failure ${failure?.kind}; Retry resumed F; fresh runs '
    '${r.rules.freshRunsOf('f').length}',
  );
}

/// A track cut while the next entry is remote too, reaching the cut by
/// playing on (no seek): mpv uses up what the proxy served, its own advance to
/// the handed next is kept (no jump that resolves the next again), the cut
/// track is skipped with a `TrackFailed` and never reports an end. The next
/// is therefore opened exactly once.
Future<void> r7TrackCutWithRemoteNext(RefreshRig r) async {
  final g = r.remotes['g']!;
  final h = r.remotes['h']!;
  r.rules.refuseFresh.add('g');
  r.notices.clear();
  r.trackEnds.clear();
  await r.play([g, h]);
  await r.playsFor(g, const Duration(seconds: 1), 'G before the cut');
  r.rules.goodRequests['g'] = _requestsOf(r, 'g');
  final cutLine = RegExp(r'^online\.proxy: cut \S+ http-403 at \d+');
  await r.until(
    () => r.logs.any(cutLine.hasMatch),
    'the proxy to cut G with http-403',
  );
  final entry = r.app.container.read(nowPlayingProvider).value?.entryId;
  expect(entry, isNotNull, reason: r.diag());
  await r.until(
    () => r.notices.whereType<TrackFailed>().isNotEmpty,
    'a TrackFailed notice for G once mpv used up the served part',
    timeout: const Duration(seconds: 150),
  );
  expect(r.notices.whereType<TrackFailed>().first.code, 'http-403');
  await r.playsFor(h, const Duration(milliseconds: 300), 'H after G');
  expect(
    r.trackEnds.where((t) => t.entryId == entry),
    isEmpty,
    reason: '${r.trackEnds}',
  );
  final opens = r.world.spy.of('h').length;
  expect(opens, 1, reason: 'H opened $opens times: mpv advance not kept');
  r.note('R7: TrackFailed for G, H plays; H opened once (mpv advance kept)');
}

/// The network is gone while a track opens: the cut lands in mpv's open
/// (probe, tail, reopen). The app pauses on the track with one offline
/// notice; it never skips, ends or goes silent.
Future<void> r6bCutWhileOpening(RefreshRig r) async {
  final i = r.remotes['i']!;
  final next = TrackId(r.localIds['IT Sylt Tag']!);
  r.rules.goodRequests['i'] = 3;
  r.rules.failFresh.add('i');
  r.notices.clear();
  r.trackEnds.clear();
  await r.play([i, next]);
  await r.until(
    () => r.notices.whereType<PlaybackPaused>().isNotEmpty,
    'a pause notice for a track cut while opening',
    timeout: const Duration(seconds: 30),
  );
  expect(
    r.notices.whereType<PlaybackPaused>().single,
    isA<PausedOffline>(),
    reason: r.diag(),
  );
  expect(r.nowId(), i, reason: r.diag());
  expect(
    r.app.container.read(playerControllerProvider).intent,
    PlayIntent.paused,
  );
  expect(r.notices.whereType<TrackFailed>(), isEmpty, reason: '${r.notices}');
  expect(r.trackEnds, isEmpty, reason: '${r.trackEnds}');
  r.rules.failFresh.remove('i');
  r.note('R6b: cut while opening paused on I with PausedOffline');
}

/// Requests the fixture has answered for [item] so far.
int _requestsOf(RefreshRig r, String item) =>
    r.world.main.requests.where((q) => q.path == '/$item.mp3').length;
