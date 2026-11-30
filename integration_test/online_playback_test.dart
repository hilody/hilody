import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanaru/src/playback/state/playback_data_providers.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/data/proxy/proxy_limits.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/playback/data/media_kit_engine.dart';
import 'package:kanaru/src/playback/domain/playable.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/domain/playback_views.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/playback/state/audio_engine_provider.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart' hide Playable;
import 'package:flutter/widgets.dart' show Size;

import '../test/online/tracks/tracks_test_support.dart' show track;
import 'support/online_playback_live.dart';
import 'support/harness.dart';
import 'support/online_proxy_fixture.dart';

/// Online playback through the loopback proxy on the real engine (libmpv),
/// against hermetic https fixtures (hosts `*.example.test`, a test
/// certificate, a fake plugin runner), plus a live Audius group.
///
/// Hermetic steps: 1 play + pins + request count; 2 seek past the head;
/// 3 remote -> remote -> local hand-over (the slotted-next fix); 4 mixed
/// queue; 5 plugin removed while a body is open; 6 crafted body; 7 Free lock;
/// 8 log hygiene. Every `[online-it]` line is for the report.
///
/// Run (Linux): `it-prepare.sh <ref> linux online_playback_test.dart`, then
/// `it-run.sh <artifact>`; the live group needs `LIVE=1` and the plugins
/// clone served on localhost:8765 (see `support/online_playback_live.dart`).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('hermetic', skip: !Platform.isLinux || liveRun, () {
    testWidgets('plugin streams play through the proxy', _hermetic);
  });

  group('live', skip: !liveRun, () {
    testWidgets('Audius plays through the proxy', liveAudius);
  });
}

const _hookProps = [
  'path',
  'file-local-options/demuxer-lavf-format',
  'file-local-options/demuxer-lavf-o',
  'stream-open-filename',
];

final _songLength = mainBodyLength;

Future<void> _hermetic(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1400, 900);
  addTearDown(tester.view.reset);

  // Set before the app starts so the start-up records reach the log scan.
  final previousLevel = Logger.root.level;
  addTearDown(() => Logger.root.level = previousLevel);
  Logger.root.level = Level.ALL;
  final logs = <String>[];
  // Every `GET <install> 206 start-end/total` the proxy answered, as
  // (start, length): what mpv asked of the proxy, not of the upstream.
  final proxyGets = <({int start, int length})>[];
  final getLine = RegExp(r'^GET \S+ 206 (\d+)-(\d+)/\d+$');
  final logSub = Logger.root.onRecord.listen((r) {
    logs.add('${r.loggerName}: ${r.message} ${r.error ?? ''}');
    if (r.loggerName != 'online.proxy') return;
    final m = getLine.firstMatch(r.message);
    if (m == null) return;
    final start = int.parse(m.group(1)!);
    proxyGets.add((start: start, length: int.parse(m.group(2)!) - start + 1));
  });
  addTearDown(logSub.cancel);

  final world = await OnlineWorld.start();
  addTearDown(world.close);
  final hooks = <Map<String, String>>[];
  final usetocErrors = <String>[];
  var token = '';
  String red(String s) => token.isEmpty ? s : s.replaceAll(token, '<token>');
  void note(String s) => debugPrint('[online-it] ${red(s)}');

  const limits = ProxyLimits(
    chunkBytes: 256 * 1024,
    minChunkProgress: 64 * 1024,
    headKeep: Duration(seconds: 5),
  );

  final app = await startKanaru(
    tester,
    overrides: [
      ...world.overrides(limits: limits),
      audioEngineFactoryProvider.overrideWith((ref) {
        final remote = ref.read(remotePlaybackProvider);
        return () {
          final player = Player(
            configuration: const PlayerConfiguration(
              logLevel: MPVLogLevel.warn,
            ),
          );
          final native = player.platform as NativePlayer;
          final engine = MediaKitEngine(player: player, remote: remote);
          // Runs after the engine's own hook: what that hook left in mpv.
          native.onLoadHooks.add(() async {
            // Production's pin first: the read-back must show what the
            // engine set, not the test's addition below.
            final r = <String, String>{};
            for (final p in _hookProps) {
              try {
                r[p] = await native.getProperty(p);
              } on Object catch (e) {
                r[p] = '<${e.runtimeType}>';
              }
            }
            // ffmpeg's mp3 demuxer reads a Xing/Info TOC only with
            // `usetoc=1`; by default a seek reads forward to the target. The
            // engine does not set it yet (follow-up), so the test adds it for
            // pinned remote mp3 items only, to check the proxy answers a real
            // ranged seek.
            final pinned = r['file-local-options/demuxer-lavf-format'] == 'mp3';
            final opts = r['file-local-options/demuxer-lavf-o'] ?? '';
            if (pinned && opts.contains('protocol_whitelist')) {
              try {
                await native.setProperty(
                  'file-local-options/demuxer-lavf-o',
                  '$opts,usetoc=1',
                );
              } on Object catch (e) {
                usetocErrors.add('$e');
              }
            }
            hooks.add(r);
          });
          // No sound in the desktop session. A small demuxer cache keeps mpv
          // from reading the whole stream ahead, so a seek past it must reach
          // the proxy (a seek inside the cache sends no request).
          for (final (k, v) in const [
            ('demuxer-max-bytes', '512KiB'),
            ('demuxer-max-back-bytes', '0'),
          ]) {
            unawaited(
              engine
                  .set(k, v)
                  .then<void>(
                    (_) {},
                    onError: (Object e) => note('could not set $k: $e'),
                  ),
            );
          }
          unawaited(
            engine
                .set('ao', 'null')
                .then<void>(
                  (_) {},
                  onError: (Object e) => note('could not set ao=null: $e'),
                ),
          );
          return engine;
        };
      }),
    ],
  );
  // The app may reset the level while starting.
  Logger.root.level = Level.ALL;
  final container = app.container;
  final commands = container.read(playbackCommandsProvider);
  final controller = container.read(playerControllerProvider);
  final writer = container.read(onlineTrackWriterProvider);
  final spy = world.spy;
  token = spy.impl.token.value;

  final ids = await app.trackIdsByTitle();
  TrackId local(String title) => TrackId(ids[title]!);
  final l1 = local('IT Sylt Tag');
  final l2 = local('IT Uslt Tag');
  final l3 = local('IT Flac Lrc Tag');
  final l4 = local('IT Ogg Plain Tag');

  // ---- seed: three plugins, five remote rows, one more plugin for F ----
  final mainInstall = await world.installStreamingPlugin(container, 'main');
  final deadInstall = await world.installStreamingPlugin(container, 'dead');
  final freeInstall = await world.installStreamingPlugin(container, 'free');
  Future<TrackId> remote(String install, String id, String title) async =>
      (await writer.upsertCards(install, [
        track(id, title: title, duration: _songLength),
      ])).single;
  final a = await remote(mainInstall, 'a', 'Shape of You');
  final b = await remote(mainInstall, 'b', 'Blinding Lights');
  final e = await remote(mainInstall, 'e', 'Levitating');
  final d = await remote(deadInstall, 'd', 'Starboy');
  final f = await remote(freeInstall, 'f', 'Watermelon Sugar');
  final locatorOf = {a: 'a', b: 'b', e: 'e', d: 'd', f: 'f'};

  // ---- observers ----
  final seen = <TrackId>[];
  final notices = <PlaybackNotice>[];
  PlaybackPosition? lastPos;
  final subs = [
    controller.nowPlaying.listen((n) {
      final t = n.trackId;
      if (t != null && (seen.isEmpty || seen.last != t)) seen.add(t);
    }),
    controller.notices.listen(notices.add),
    controller.position.listen((p) => lastPos = p),
  ];
  addTearDown(() async {
    for (final s in subs) {
      await s.cancel();
    }
  });
  TrackId? nowId() => container.read(nowPlayingProvider).value?.trackId;
  bool playing() => container.read(nowPlayingProvider).value?.playing ?? false;
  Duration pos() => lastPos?.position ?? Duration.zero;
  bool advancing(TrackId id, Duration atLeast) =>
      nowId() == id &&
      playing() &&
      lastPos?.entryId == container.read(nowPlayingProvider).value?.entryId &&
      pos() >= atLeast;
  String diag() =>
      'now=${nowId()} playing=${playing()} pos=${pos()} seen=$seen '
      'notices=${notices.map((n) => n.runtimeType).toList()} '
      'hits=${[for (final l in locatorOf.values) '$l:${world.mainHits(l)}']}';
  Future<void> until(
    bool Function() cond,
    String what, {
    Duration timeout = const Duration(seconds: 40),
  }) => app.pumpUntil(cond, what: '$what [${diag()}]', timeout: timeout);
  Future<void> playsFor(TrackId id, Duration atLeast, String what) =>
      until(() => advancing(id, atLeast), '$what to play for $atLeast');
  Uri urlOf(String locator) => spy.of(locator).first.uri;
  int rangeStart(String? header) => int.parse(
    RegExp(r'bytes=(\d+)-').firstMatch(header ?? '')?.group(1) ?? '-1',
  );
  const songs = PlayContext(PlayContextKind.songs);
  // A hang becomes a failure naming the call, not an it-run timeout.
  Future<T> bounded<T>(Future<T> f, String what) => f.timeout(
    const Duration(seconds: 30),
    onTimeout: () => throw TestFailure('$what did not finish in 30 s'),
  );
  // The proxy path is `/<token>/source-plugin/<install>/<gen>/<item>`: the
  // item id is exactly the last segment (the token is random base64url).
  String? itemOf(Map<String, String> hook) =>
      Uri.tryParse(hook['path'] ?? '')?.pathSegments.lastOrNull;

  // ---- 1. play remote A ----
  final tapped = Stopwatch()..start();
  await bounded(
    commands.playTracks([a, b, l1], context: songs),
    'playTracks A',
  );
  await playsFor(a, const Duration(milliseconds: 300), 'A');
  final firstSoundMs = tapped.elapsedMilliseconds;
  final aOpen = spy.of('a').first;
  final pinned = hooks.firstWhere((h) => itemOf(h) == 'a');
  expect(pinned['file-local-options/demuxer-lavf-format'], 'mp3');
  expect(
    pinned['file-local-options/demuxer-lavf-o'],
    allOf(contains('protocol_whitelist'), contains('none')),
  );
  await playsFor(a, const Duration(seconds: 3), 'A');
  await playsFor(a, const Duration(seconds: 20), 'A (20 s)');
  final hitsA20 = world.mainHits('a');
  note(
    'step 1: tap -> position>0.3 s $firstSoundMs ms; open answered after '
    '${aOpen.answeredAtMs} ms; head ${aOpen.headBytes} B; fixture requests '
    'for A over 20 s: $hitsA20; hook ${jsonEncode(pinned.map((k, v) => MapEntry(k, red(v))))}',
  );
  note(
    'step 1: A requests (path range): ${[for (final r in world.main.requests.where((r) => r.path == '/a.mp3')) r.range].join(' | ')}',
  );
  // The plan's "<= 3" cannot hold with 256 KiB chunks: mpv reads several
  // MiB ahead through the socket buffers, so one pass is dozens of chunk
  // requests. What keeps its meaning (no upstream amplification): no byte
  // range is requested more than twice (mpv's probe and its restart after the
  // tail probe each read the start once).
  final perRange = <String, int>{};
  for (final r in world.main.requests.where((r) => r.path == '/a.mp3')) {
    perRange.update('${r.range}', (n) => n + 1, ifAbsent: () => 1);
  }
  expect(
    perRange.values.fold<int>(0, (m, n) => n > m ? n : m),
    lessThanOrEqualTo(2),
    reason: '$perRange',
  );

  // ---- 2. seek A to 50 % ----
  expect(
    usetocErrors,
    isEmpty,
    reason: 'the test could not add usetoc=1 to the pinned mp3 item',
  );
  final getsBefore = proxyGets.length;
  await bounded(controller.seek(_songLength ~/ 2), 'seek to 50 %');
  await until(
    () => advancing(a, _songLength ~/ 2 + const Duration(seconds: 1)),
    'A to play on past 50 %',
  );
  // The seek must make mpv open a NEW body at the target: a GET starting at
  // >= 40 % of the stream. A tail probe is short, so only bodies longer than
  // 64 KiB count. This also guards against a seek that downloads everything
  // up to the target by reading forward (mobile data): then the proxy sees no
  // new GET and the test fails here.
  final seekGets = proxyGets.skip(getsBefore).toList();
  note(
    'step 2: proxy GET starts after the seek (start/length): '
    '${seekGets.map((g) => '${g.start}/${g.length}').join(', ')}',
  );
  expect(
    seekGets.any((g) => g.start >= mainBodyBytes * 0.4 && g.length > 64 * 1024),
    isTrue,
    reason:
        'the seek to 50 % opened no new proxy body near the target (mpv read '
        'forward instead?): $seekGets',
  );
  expect(nowId(), a);
  // The old body stopped: once the seek settled, the upstream is read only
  // near the new position, never again in the skipped range.
  await Future<void>.delayed(const Duration(seconds: 1));
  final settled = world.main.requests.length;
  await Future<void>.delayed(const Duration(seconds: 3));
  final late = world.main.requests
      .skip(settled)
      .where((r) => r.path == '/a.mp3')
      .map((r) => rangeStart(r.range))
      .toList();
  note('step 2: upstream A range starts 1-4 s after the seek: $late');
  expect(
    late.every((s) => s >= mainBodyBytes * 0.4),
    isTrue,
    reason: 'the old body kept downloading the skipped part: $late',
  );

  // ---- 3. gapless hand-over A -> B (remote) -> L1 (local as the next) ----
  await bounded(
    controller.seek(_songLength - const Duration(seconds: 3)),
    'seek A near its end',
  );
  // Mpv reads forward through the open body to the seek target: wait for A to
  // be near its end first, then time the hand-over alone.
  await playsFor(a, _songLength - const Duration(seconds: 2), 'A near its end');
  final remainingA = _songLength - pos();
  final handover = Stopwatch()..start();
  await playsFor(b, const Duration(milliseconds: 300), 'B');
  final gapMs = handover.elapsedMilliseconds - remainingA.inMilliseconds - 300;
  note(
    'step 3: A end -> B sound: ${handover.elapsedMilliseconds} ms after A was '
    '${remainingA.inMilliseconds} ms from its end; hand-over gap about '
    '$gapMs ms (position tick resolution applies)',
  );
  await playsFor(b, const Duration(seconds: 2), 'B');
  expect(
    spy.of('b').map((o) => o.abandoned),
    everyElement(isFalse),
    reason: 'B\'s abandoned signal fired while B plays',
  );
  expect(spy.of('b').first.options?.format, 'mp3');
  await bounded(
    controller.seek(_songLength - const Duration(seconds: 3)),
    'seek B near its end',
  );
  await playsFor(b, _songLength - const Duration(seconds: 2), 'B near its end');
  expect(spy.of('b').map((o) => o.abandoned), everyElement(isFalse));
  // Step 4: the local track after the remote ones (mixed queue).
  await playsFor(l1, const Duration(milliseconds: 300), 'the local L1');
  expect(await bounded(spy.failureOf(urlOf('b')), 'failureOf(B)'), isNull);
  final bStarts = [
    for (final r in world.main.requests.where((r) => r.path == '/b.mp3'))
      rangeStart(r.range),
  ];
  note('step 3: B range starts ${bStarts.join(',')}; failureOf(B) null');
  expect(
    // The tail probe (128 B) does not count: the body itself must have read
    // the last chunk.
    bStarts.any(
      (s) => s >= mainBodyBytes - 256 * 1024 && s < mainBodyBytes - 1024,
    ),
    isTrue,
    reason: 'the last chunk of B was never read: $bStarts',
  );
  expect(seen.take(3), [a, b, l1]);
  note('step 4: mixed queue played A, B, local');

  // ---- 5. remove the plugin while remote D plays ----
  notices.clear();
  // Hold the chunk that continues the head (not the tail probe), so a body
  // is open and waiting when the plugin goes.
  world.main.holdHead = Completer<void>();
  world.main.holdFromIndex = world.main.requests.length;
  world.main.holdWhere = (r) {
    final start = rangeStart(r.range);
    return r.path == '/d.mp3' && start > 0 && start < mainBodyBytes ~/ 2;
  };
  await bounded(commands.playTracks([d, l2], context: songs), 'playTracks D');
  await playsFor(d, const Duration(seconds: 1), 'D');
  final removing = Stopwatch()..start();
  // The held body may keep the removal waiting: bound it, release the hold
  // either way so the world closes cleanly.
  try {
    await bounded(
      container.read(pluginRowsProvider).remove(deadInstall),
      'removing the plugin while a body is held',
    );
  } on Object {
    world.main.holdHead!.complete();
    rethrow;
  }
  await playsFor(l2, const Duration(milliseconds: 300), 'L2 after the removal');
  final dFailure = await bounded(spy.failureOf(urlOf('d')), 'failureOf(D)');
  note(
    'step 5: remove -> next local playing in ${removing.elapsedMilliseconds} ms; '
    'failureOf(D)=${dFailure?.kind}; notices '
    '${notices.map((n) => n.runtimeType).toList()}',
  );
  world.main.holdHead!.complete();
  expect(dFailure?.kind, RemoteFailureKind.sourceRemoved);
  // A cut body reaches the player as an early end of file, not as a failure
  // (the controller's cut rule is a later plan), so no skip notice exists to
  // assert here: the notices are only logged.
  expect(playing(), isTrue);

  // ---- 6. crafted body for E ----
  notices.clear();
  final craftedBefore = world.crafted.requests.length;
  await bounded(commands.playTracks([e, l3], context: songs), 'playTracks E');
  await playsFor(
    l3,
    const Duration(milliseconds: 300),
    'L3 after the crafted E',
  );
  final eOpen = spy.of('e').first;
  expect(eOpen.answered, isTrue);
  expect(eOpen.options, isNull, reason: 'a playlist body must be refused');
  final eHooks = hooks.where((h) => itemOf(h) == 'e').toList();
  note(
    'step 6: E refused; notices ${notices.map((n) => n.runtimeType).toList()}; '
    'hook entries for E ${eHooks.length}; fixture requests '
    '${world.crafted.requests.length - craftedBefore}; tripwire requests '
    '${world.tripwire.requests}',
  );
  await until(
    () => notices.isNotEmpty,
    'the notice for E',
    timeout: const Duration(seconds: 20),
  );
  expect(world.tripwire.requests, 0);
  for (final h in eHooks) {
    expect(h['stream-open-filename'], 'kanaru-refused://');
  }
  expect(
    notices.whereType<TrackFailed>().map((n) => n.cause),
    contains(RemoteFailureCause.formatUnsupported),
    reason: notices.map((n) => n.runtimeType).toString(),
  );

  // ---- 7. Free lock ----
  notices.clear();
  world.locked.add(freeInstall);
  // The lock gate reuses an answer for gateReuse: wait it out so the new
  // lock is what the proxy sees, whatever step 6 left in the cache.
  await Future<void>.delayed(
    limits.gateReuse + const Duration(milliseconds: 300),
  );
  await bounded(commands.playTracks([f, l4], context: songs), 'playTracks F');
  await playsFor(
    l4,
    const Duration(milliseconds: 300),
    'L4 after the locked F',
  );
  note(
    'step 7: F locked; notices ${notices.map((n) => n.runtimeType).toList()}; '
    'fixture hits for F ${world.mainHits('f')}; lock calls ${world.lockCalls}',
  );
  await until(
    () => notices.whereType<TrackSkipped>().isNotEmpty,
    'the skip notice for F',
    timeout: const Duration(seconds: 20),
  );
  expect(
    notices.whereType<TrackSkipped>().map((n) => n.reason),
    contains(UnplayableReason.proLocked),
  );
  expect(world.mainHits('f'), 0);

  // ---- 8. logs ----
  // `logs` has been collecting since before startKanaru (level ALL), so the
  // start-up records are scanned too.
  await bounded(controller.pause(), 'pause');
  final bad = [
    for (final line in logs)
      if (line.contains(token) ||
          line.contains('example.test') ||
          line.contains('?'))
        red(line),
  ];
  note('step 8: ${logs.length} log lines; ${bad.length} with a secret or "?"');
  for (final line in bad.take(20)) {
    note('step 8 offending line: $line');
  }
  expect(bad, isEmpty);
  final proxyLines = logs.where((l) => l.startsWith('online.proxy')).length;
  note('step 8: $proxyLines online.proxy lines, all clean');
  note(
    'request log (index path range): ${[for (var i = 0; i < world.main.requests.length; i++) '$i ${world.main.requests[i].path} ${world.main.requests[i].range}'].join(' | ')}',
  );
}
