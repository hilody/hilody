import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/data/proxy/proxy_limits.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/playback/data/media_kit_engine.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/domain/playback_views.dart';
import 'package:kanaru/src/playback/state/audio_engine_provider.dart';
import 'package:kanaru/src/playback/state/playback_data_providers.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart' hide Playable;

import '../../test/online/proxy/support/fixture_upstream.dart';
import '../../test/online/tracks/tracks_test_support.dart' show track;
import 'harness.dart';
import 'online_proxy_fixture.dart';

/// Short limits so a step lasts seconds: 1 MiB chunks, a 2 s stall, a 3 s
/// expiry margin and a 100 ms first reconnect wait.
const refreshLimits = ProxyLimits(
  chunkBytes: 1024 * 1024,
  minChunkProgress: 64 * 1024,
  headKeep: Duration(seconds: 5),
  stall: Duration(seconds: 2),
  expiryMargin: Duration(seconds: 3),
  reconnectDelay: Duration(milliseconds: 100),
);

/// One `stream` run the fake plugin answered.
typedef StreamRun = ({String item, bool fresh, int sig, int atMs});

/// What the fake `stream.js` and the fixture do for each item: the link has
/// a `sig` that a fresh run bumps, the fixture refuses an old `sig` after its
/// first [goodRequests] requests, and the first answer may expire soon.
class LinkRules {
  /// The `sig` of the current link of each item (1 until a fresh run).
  final sig = <String, int>{};

  /// Item -> requests of `sig=1` the fixture serves before it answers 403.
  final goodRequests = <String, int>{};

  /// Items whose fresh run answers the same link again.
  final refuseFresh = <String>{};

  /// Item -> expiry of its first answer, from the run.
  final expiry = <String, Duration>{};
  final runs = <StreamRun>[];

  /// Item -> wall-clock time until which the `sig=1` link stays valid (a real
  /// CDN keeps an unexpired signed link working after a fresh run).
  final firstLinkExpiry = <String, DateTime>{};

  /// `<item> <query>` of every 403 the fixture answered.
  final forbidden = <String>[];
  final clock = Stopwatch()..start();

  RunOutcome answer(String item, bool fresh) {
    if (fresh && !refuseFresh.contains(item)) {
      sig.update(item, (n) => n + 1, ifAbsent: () => 2);
    }
    final n = sig[item] ?? 1;
    runs.add((
      item: item,
      fresh: fresh,
      sig: n,
      atMs: clock.elapsedMilliseconds,
    ));
    final expires = n == 1 ? expiry[item] : null;
    if (expires != null) {
      // Same answer may be issued again; keep the latest declared expiry.
      firstLinkExpiry[item] = DateTime.now().add(expires);
    }
    return RunOk(
      jsonEncode({
        'url': 'https://stream.example.test/$item.mp3?sig=$n',
        'mimeType': 'audio/mpeg',
        if (expires != null)
          'expiresAtMs': DateTime.now().add(expires).millisecondsSinceEpoch,
      }),
    );
  }

  /// `ok` when the fixture serves [r], else null (answers 403).
  String? check(FixtureUpstream main, FixtureRequest r) {
    final item = r.path.substring(1).replaceAll('.mp3', '');
    final good = goodRequests[item];
    final late =
        good != null &&
        main.requests.where((x) => x.path == r.path).length > good;
    final firstExpiry = firstLinkExpiry[item];
    final firstStillValid =
        firstExpiry != null &&
        !late &&
        r.query == 'sig=1' &&
        DateTime.now().isBefore(firstExpiry);
    final ok =
        (r.query == 'sig=${sig[item] ?? 1}' && !(late && r.query == 'sig=1')) ||
        firstStillValid;
    if (!ok) forbidden.add('$item ${r.query}');
    return ok ? 'ok' : null;
  }

  Iterable<StreamRun> freshRunsOf(String item) =>
      runs.where((r) => r.item == item && r.fresh);
}

/// The real app on the real engine against the hermetic fixture, with what
/// the refresh steps observe: notices, position, proxy logs and GETs.
class RefreshRig {
  RefreshRig._(this.tester, this.world, this.app);

  final WidgetTester tester;
  final OnlineWorld world;
  final RunningApp app;
  final rules = LinkRules();
  final logs = <String>[];

  /// Every `GET <install> <status> start-end/total` the proxy answered.
  final gets = <({int start, int end, int atMs})>[];
  final notices = <PlaybackNotice>[];
  final seen = <TrackId>[];
  PlaybackPosition? lastPos;
  late final Map<String, TrackId> remotes;
  late final Map<String, int> localIds;
  late final String install;
  final _getLine = RegExp(r'^GET \S+ \d+ (\d+)-(\d+)/\d+$');

  static const songs = PlayContext(PlayContextKind.songs);

  static Future<RefreshRig> start(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);
    final previous = Logger.root.level;
    addTearDown(() => Logger.root.level = previous);
    Logger.root.level = Level.ALL;
    final world = await OnlineWorld.start();
    addTearDown(world.close);
    final box = <RefreshRig>[];
    final early = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(
      (r) => box.isEmpty ? early.add(r) : box.first._record(r),
    );
    addTearDown(sub.cancel);
    final app = await startKanaru(
      tester,
      overrides: [
        ...world.overrides(limits: refreshLimits),
        audioEngineFactoryProvider.overrideWith((ref) {
          final remote = ref.read(remotePlaybackProvider);
          return () {
            final player = Player(
              configuration: const PlayerConfiguration(
                logLevel: MPVLogLevel.warn,
              ),
            );
            final engine = MediaKitEngine(player: player, remote: remote);
            // No sound in the desktop session.
            unawaited(
              engine.set('ao', 'null').then<void>((_) {}, onError: (_) {}),
            );
            return engine;
          };
        }),
      ],
    );
    Logger.root.level = Level.ALL;
    final rig = RefreshRig._(tester, world, app);
    box.add(rig);
    early.forEach(rig._record);
    await rig._seed();
    return rig;
  }

  Future<void> _seed() async {
    final c = app.container;
    install = await world.installStreamingPlugin(c, 'main');
    world.runner.on(install, 'stream', (request, _) {
      final input = request.input! as Map;
      return rules.answer(input['id']! as String, input['fresh'] == true);
    });
    world.main.forbidUnless((r) => rules.check(world.main, r), {'ok'});
    final writer = c.read(onlineTrackWriterProvider);
    remotes = {};
    for (final item in ['a', 'b', 'c', 'd', 'e']) {
      remotes[item] = (await writer.upsertCards(install, [
        track(item, title: 'IT refresh $item', duration: mainBodyLength),
      ])).single;
    }
    localIds = await app.trackIdsByTitle();
    final controller = c.read(playerControllerProvider);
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
  }

  void _record(LogRecord r) {
    final line = '${r.loggerName}: ${r.message} ${r.error ?? ''}';
    logs.add(line);
    if (r.loggerName != 'online.proxy') return;
    final m = _getLine.firstMatch(r.message);
    if (m != null) {
      gets.add((
        start: int.parse(m.group(1)!),
        end: int.parse(m.group(2)!),
        atMs: rules.clock.elapsedMilliseconds,
      ));
    }
  }

  TrackId? nowId() => app.container.read(nowPlayingProvider).value?.trackId;
  bool playing() =>
      app.container.read(nowPlayingProvider).value?.playing ?? false;
  Duration pos() => lastPos?.position ?? Duration.zero;
  bool advancing(TrackId id, Duration atLeast) =>
      nowId() == id &&
      playing() &&
      lastPos?.entryId ==
          app.container.read(nowPlayingProvider).value?.entryId &&
      pos() >= atLeast;

  String diag() =>
      'now=${nowId()} playing=${playing()} pos=${pos()} seen=$seen '
      'notices=${notices.map((n) => n.runtimeType).toList()}';

  Future<void> until(
    bool Function() cond,
    String what, {
    Duration timeout = const Duration(seconds: 40),
  }) => app.pumpUntil(cond, what: '$what [${diag()}]', timeout: timeout);

  Future<void> playsFor(TrackId id, Duration atLeast, String what) =>
      until(() => advancing(id, atLeast), '$what to play for $atLeast');

  Future<void> seek(Duration to) => bounded(
    app.container.read(playerControllerProvider).seek(to),
    'seek to $to',
  );

  Future<T> bounded<T>(Future<T> f, String what) => f.timeout(
    const Duration(seconds: 30),
    onTimeout: () => throw TestFailure('$what did not finish in 30 s'),
  );

  Future<void> play(List<TrackId> queue) => bounded(
    app.container
        .read(playbackCommandsProvider)
        .playTracks(queue, context: songs),
    'playTracks',
  );

  void note(String s) => debugPrint(
    '[online-it] ${s.replaceAll(world.spy.impl.token.value, '<token>')}',
  );

  Uri urlOf(String item) => world.spy.of(item).first.uri;

  int rangeStart(String? header) => int.parse(
    RegExp(r'bytes=(\d+)-').firstMatch(header ?? '')?.group(1) ?? '-1',
  );
}
