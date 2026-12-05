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
  r.rules.goodRequests['f'] = 3;
  r.rules.failFresh.add('f');
  r.notices.clear();
  r.trackEnds.clear();
  await r.play([f, next]);
  await r.playsFor(f, const Duration(seconds: 1), 'F before the cut');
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

/// A track cut while the next entry is remote too: mpv's own advance is kept
/// (no jump that resolves the next again), the cut track is skipped with a
/// `TrackFailed` and never reports an end.
Future<void> r7TrackCutWithRemoteNext(RefreshRig r) async {
  final g = r.remotes['g']!;
  final h = r.remotes['h']!;
  r.rules.goodRequests['g'] = 3;
  r.rules.refuseFresh.add('g');
  r.notices.clear();
  r.trackEnds.clear();
  await r.play([g, h]);
  await r.playsFor(g, const Duration(seconds: 1), 'G before the cut');
  final cutLine = RegExp(r'^online\.proxy: cut \S+ http-403 at \d+');
  await r.until(
    () => r.logs.any(cutLine.hasMatch),
    'the proxy to cut G with http-403',
  );
  final entry = r.app.container.read(nowPlayingProvider).value?.entryId;
  expect(entry, isNotNull, reason: r.diag());
  await r.seek(_at(0.5));
  await r.until(
    () => r.notices.whereType<TrackFailed>().isNotEmpty,
    'a TrackFailed notice for G',
    timeout: const Duration(seconds: 20),
  );
  expect(r.notices.whereType<TrackFailed>().first.code, 'http-403');
  await r.playsFor(h, const Duration(milliseconds: 300), 'H after G');
  expect(
    r.trackEnds.where((t) => t.entryId == entry),
    isEmpty,
    reason: '${r.trackEnds}',
  );
  final opens = r.world.spy.of('h').length;
  expect(opens, inInclusiveRange(1, 2), reason: 'H opened $opens times');
  r.note(
    'R7: TrackFailed for G, H plays; H opened $opens time(s) '
    '(${opens == 1 ? "mpv advance kept" : "the stall path jumped"})',
  );
}
