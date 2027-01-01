import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/playback/data/media_kit_engine.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/sleep_stop_policy.dart';
import 'package:hilody/src/playback/state/audio_engine_provider.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart' hide Playable;

import '../../test/online/tracks/tracks_test_support.dart' show track;
import 'harness.dart';
import 'online_proxy_fixture.dart';
import 'online_refresh_links.dart';

export 'online_refresh_links.dart';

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
  final trackEnds = <TrackEnd>[];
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
    final app = await startHilody(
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
    world.runner.on(install, 'music.stream', (request, _) {
      final input = request.input! as Map;
      return rules.answer(input['id']! as String, input['fresh'] == true);
    });
    world.main.forbidUnless((r) => rules.check(world.main, r), {'ok'});
    final writer = c.read(onlineTrackWriterProvider);
    remotes = {};
    for (final item in ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i']) {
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
      controller.trackEnds.listen(trackEnds.add),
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
  }) async {
    try {
      await app.pumpUntil(cond, what: what, timeout: timeout);
    } on TestFailure catch (e) {
      // The state is read when the wait fails, not when it starts.
      throw TestFailure('${e.message} [${diag()}]');
    }
  }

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
