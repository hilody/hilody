import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import 'online_proxy_fixture.dart';
import 'online_refresh_rig.dart';

Duration _at(double share) =>
    Duration(microseconds: (mainBodyLength.inMicroseconds * share).round());

/// The fixture requests of `/<item>.mp3` as `start:query`.
List<String> _requests(RefreshRig r, String item) => [
  for (final q in r.world.main.requests.where((q) => q.path == '/$item.mp3'))
    '${r.rangeStart(q.range)}:${q.query}',
];

/// A body reset in the middle: the proxy reconnects at the byte it had
/// reached and mpv never notices. Plays on past a seek and advances.
Future<void> r1Reconnect(RefreshRig r) async {
  final a = r.remotes['a']!;
  final b = r.remotes['b']!;
  r.world.main.resetAfter(3 * 1024 * 1024);
  await r.play([a, b]);
  await r.until(
    () => r.world.main.lastResetOffset != null,
    'the fixture to reset a body',
  );
  final cutAt = r.world.main.lastResetOffset!;
  await r.playsFor(a, const Duration(seconds: 2), 'A after the reset');
  final starts = [
    for (final q in r.world.main.requests.where((q) => q.path == '/a.mp3'))
      r.rangeStart(q.range),
  ];
  // The reconnect asks for the byte after the last one the client got; the
  // proxy sends what it read, so the start sits at or just below the reset.
  expect(
    starts.any((s) => s <= cutAt && s >= cutAt - 256 * 1024),
    isTrue,
    reason: 'no request at the reset offset $cutAt: $starts',
  );
  await r.seek(_at(0.9));
  await r.until(
    () => r.advancing(a, _at(0.9) + const Duration(seconds: 1)),
    'A to play on past 90 %',
  );
  expect(
    await r.bounded(r.world.spy.failureOf(r.urlOf('a')), 'failureOf'),
    isNull,
  );
  expect(r.notices, isEmpty, reason: '${r.notices}');
  await r.seek(mainBodyLength - const Duration(seconds: 3));
  await r.playsFor(
    a,
    mainBodyLength - const Duration(seconds: 2),
    'A near end',
  );
  await r.playsFor(b, const Duration(milliseconds: 300), 'B after A');
  r.note(
    'R1: reset at offset $cutAt; A requests start:query ${_requests(r, 'a').join(' ')}; '
    'no notice, failureOf(A) null, A advanced to B',
  );
}

/// The link dies after the first chunks: exactly one `fresh` run, then the
/// body goes on with the new link.
Future<void> r2Forbidden(RefreshRig r) async {
  final c = r.remotes['c']!;
  r.rules.goodRequests['c'] = 3;
  r.notices.clear();
  await r.play([c]);
  await r.until(
    () => r.rules.freshRunsOf('c').isNotEmpty,
    'one fresh run after the 403',
  );
  await r.seek(_at(0.5));
  await r.until(
    () => r.advancing(c, _at(0.5) + const Duration(seconds: 1)),
    'C to play on past 50 %',
  );
  expect(r.rules.freshRunsOf('c'), hasLength(1), reason: '${r.rules.runs}');
  expect(
    _requests(r, 'c').where((q) => q.endsWith('sig=2')),
    isNotEmpty,
    reason: 'nothing asked the fresh link',
  );
  expect(
    await r.bounded(r.world.spy.failureOf(r.urlOf('c')), 'failureOf'),
    isNull,
  );
  expect(r.notices, isEmpty, reason: '${r.notices}');
  r.note(
    'R2: fresh runs ${r.rules.freshRunsOf('c').length}; 403s ${r.rules.forbidden}; '
    'C requests start:query ${_requests(r, 'c').join(' ')}',
  );
}

/// A link that expires inside the margin is refreshed early, once, before
/// any request meets a 403. The throttled fixture (about 1 MiB/s) keeps the
/// read-ahead longer than the margin, so the chunk opens are paced by it.
Future<void> r3EarlyExpiry(RefreshRig r) async {
  final d = r.remotes['d']!;
  r.rules.expiry['d'] = const Duration(seconds: 6);
  r.world.main
    ..piece = 64 * 1024
    ..pauseBetweenPieces = const Duration(milliseconds: 60);
  addTearDown(() {
    r.world.main
      ..piece = 0
      ..pauseBetweenPieces = Duration.zero;
  });
  r.notices.clear();
  await r.play([d]);
  await r.until(
    () => r.rules.freshRunsOf('d').isNotEmpty,
    'the early fresh run',
    timeout: const Duration(seconds: 30),
  );
  // Nothing else may refresh afterwards (the fresh answer has no expiry).
  await Future<void>.delayed(const Duration(seconds: 4));
  final first = r.rules.runs.firstWhere((x) => x.item == 'd');
  final fresh = r.rules.freshRunsOf('d').toList();
  expect(fresh, hasLength(1), reason: '${r.rules.runs}');
  final lateMs = fresh.single.atMs - first.atMs;
  expect(
    lateMs,
    inInclusiveRange(2800, 8000),
    reason: 'early run after $lateMs ms',
  );
  final asked = _requests(r, 'd');
  final adoptAt = asked.indexWhere((q) => q.endsWith('sig=2'));
  expect(adoptAt, isNonNegative, reason: '$asked');
  expect(
    asked.skip(adoptAt).where((q) => q.endsWith('sig=1')),
    isEmpty,
    reason: 'the old link was used after the adopt: $asked',
  );
  expect(
    r.rules.forbidden.where((q) => q.startsWith('d ')),
    isEmpty,
    reason: 'a 403 was answered',
  );
  expect(r.notices, isEmpty);
  r.note(
    'R3: early fresh run $lateMs ms after the first answer; D requests ${asked.join(' ')}',
  );
}

/// The fresh link is refused too: the record is track `http-403`, held, the
/// next GET is 404, and every GET after the cut is logged so the docs can say
/// whether mpv asks again for a body the proxy ended short.
Future<void> r5Dead(RefreshRig r) async {
  final e = r.remotes['e']!;
  final next = TrackId(r.localIds['IT Sylt Tag']!);
  r.rules.goodRequests['e'] = 3;
  r.rules.refuseFresh.add('e');
  r.notices.clear();
  await r.play([e, next]);
  final cutLine = RegExp(r'^online\.proxy: cut \S+ http-403 at \d+');
  await r.until(
    () => r.logs.any(cutLine.hasMatch),
    'the proxy to cut with http-403',
  );
  final logAt = r.logs.length;
  final getsAt = r.gets.length;
  final fixtureAt = r.world.main.requests.length;
  final failure = await r.bounded(
    r.world.spy.failureOf(r.urlOf('e')),
    'failureOf',
  );
  expect(failure?.kind, RemoteFailureKind.track);
  expect(failure?.code, 'http-403');
  expect(r.rules.freshRunsOf('e'), hasLength(1), reason: '${r.rules.runs}');
  // A new GET of the dead playthrough is 404 and adds no record.
  final client = HttpClient();
  try {
    final req = await client.getUrl(r.urlOf('e'));
    req.headers.set('range', 'bytes=0-0');
    final res = await req.close();
    await res.drain<void>();
    expect(res.statusCode, 404);
  } finally {
    client.close(force: true);
  }
  expect(
    r.world.main.requests.length,
    fixtureAt,
    reason: 'the dead url reached the upstream',
  );
  // Make mpv ask for what is left, then let it advance.
  await r.seek(mainBodyLength - const Duration(seconds: 3));
  var advanced = true;
  try {
    await r.playsFor(next, const Duration(milliseconds: 300), 'the next track');
  } on TestFailure {
    advanced = false;
  }
  final after = await r.bounded(
    r.world.spy.failureOf(r.urlOf('e')),
    'failureOf',
  );
  expect(after?.code, 'http-403');
  expect(after?.kind, RemoteFailureKind.track);
  final proxyLines = r.logs
      .skip(logAt)
      .where((l) => l.startsWith('online.proxy'))
      .toList();
  r.note(
    'R5: cut http-403 recorded, next GET 404, record kept after the seek; '
    'mpv advanced: $advanced; proxy GETs after the cut '
    '${[for (final g in r.gets.skip(getsAt)) '${g.start}-${g.end}@${g.atMs}ms'].join(' ')}; '
    'fixture requests after the cut ${r.world.main.requests.length - fixtureAt}; '
    'proxy lines after the cut: ${proxyLines.join(' | ')}',
  );
}

/// No token, query, or host in the proxy's own log lines.
void checkLogHygiene(RefreshRig r) {
  final token = r.world.spy.impl.token.value;
  final bad = [
    for (final line in r.logs)
      if (line.startsWith('online.proxy') &&
          (line.contains(token) ||
              line.contains('example.test') ||
              line.contains('?')))
        line.replaceAll(token, '<token>'),
  ];
  r.note('log hygiene: ${r.logs.length} lines, ${bad.length} offending');
  expect(bad, isEmpty);
}
