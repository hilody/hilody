import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart' hide Playable;
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/playback/state/playback_data_providers.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/library/ui/browse/play_actions.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/state/search/online_search_controller.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/state/search/play_queue_cards.dart';
import 'package:kanaru/src/playback/data/media_kit_engine.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/domain/playable.dart';
import 'package:kanaru/src/playback/domain/playback_views.dart';
import 'package:kanaru/src/playback/state/audio_engine_provider.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/plugins/domain/catalog/repo_url.dart';
import 'package:kanaru/src/plugins/domain/install/install_result.dart';
import 'package:kanaru/src/plugins/domain/install/repo_results.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_services_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';

import 'harness.dart';
import 'online_proxy_fixture.dart';

/// Whether the live group runs: `LIVE=1` in the environment (Linux) or
/// `--dart-define=LIVE=1` (phone).
final liveRun =
    Platform.environment['LIVE'] == '1' || const bool.fromEnvironment('LIVE');

const _servedRepository = 'http://localhost:8765/plugins.json';

/// The real app, the real Audius plugin and the real network: install from
/// the served plugins clone, search "Blinding Lights", play the first track
/// for 20 s, seek once, press next once. Prints the first-byte time, the
/// hand-over gap and the size of the first ID3 tag as `[online-it-live]`.
Future<void> liveAudius(WidgetTester tester) async {
  if (Platform.isLinux) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);
  }
  void note(String s) => debugPrint('[online-it-live] $s');
  final previousLevel = Logger.root.level;
  addTearDown(() => Logger.root.level = previousLevel);
  Logger.root.level = Level.ALL;
  // Every `GET <install> 206 start-end/total` the proxy answered, as
  // (start, length): what mpv asked of the proxy.
  final proxyGets = <({int start, int length, int total})>[];
  final getLine = RegExp(r'^GET \S+ 206 (\d+)-(\d+)/(\d+)$');
  final logSub = Logger.root.onRecord.listen((r) {
    if (r.loggerName != 'online.proxy') return;
    final m = getLine.firstMatch(r.message);
    if (m == null) return;
    final start = int.parse(m.group(1)!);
    proxyGets.add((
      start: start,
      length: int.parse(m.group(2)!) - start + 1,
      total: int.parse(m.group(3)!),
    ));
  });
  addTearDown(logSub.cancel);

  // What the engine's own load hook left in mpv for each load, plus the demuxer
  // cache at the time of the seek (a seek inside the cache sends no request).
  final hookReads = <String>[];
  final capReads = <String>[];
  NativePlayer? native;
  final spy = SpyHolder();
  final app = await startKanaru(
    tester,
    overrides: [
      spy.override,
      audioEngineFactoryProvider.overrideWith((ref) {
        final remote = ref.read(remotePlaybackProvider);
        return () {
          final player = Player(
            configuration: const PlayerConfiguration(
              logLevel: MPVLogLevel.warn,
            ),
          );
          native = player.platform as NativePlayer;
          final engine = MediaKitEngine(
            player: player,
            remote: remote,
            remoteCache: const {
              'demuxer-max-bytes': 512 * 1024,
              'demuxer-max-back-bytes': 0,
            },
          );
          native!.onLoadHooks.add(() async {
            try {
              hookReads.add(
                await native!.getProperty('file-local-options/demuxer-lavf-o'),
              );
              capReads.add(
                await native!.getProperty(
                  'file-local-options/demuxer-max-bytes',
                ),
              );
            } on Object catch (e) {
              hookReads.add('<${e.runtimeType}>');
            }
          });
          // No sound in the desktop session; the phone plays for real.
          if (Platform.isLinux) unawaited(engine.set('ao', 'null'));
          // The per-file cap in `remoteCache` above is TEST-ONLY (512 KiB).
          // Production caps remote entries on Android at 16 MiB forward /
          // 4 MiB back, which can still hold a whole track, so a seek is
          // often served from memory and sends no request. The small cap
          // makes the seek reach the proxy, which proves the `usetoc=1` TOC
          // seek. No global cap is set: only the per-file one can do it.
          return engine;
        };
      }),
    ],
  );
  final c = app.container;

  // ---- 1. install Audius like the plugin store's button ----
  final services = c.read(pluginServicesProvider);
  final added = await services.repos.add(_servedRepository);
  final int repoId;
  switch (added) {
    case RepoAdded(repoId: final id):
      repoId = id;
    case RepoAddFailed(error: RepoError.duplicate):
      repoId =
          (await c
                  .read(pluginRepoRowsProvider)
                  .byUrl(canonicalRepoUrl(_servedRepository)!))!
              .id;
    case RepoAddFailed(:final error):
      throw TestFailure(
        'repository $_servedRepository refused ($error); is '
        '`python3 -m http.server 8765` running in the plugins clone?',
      );
  }
  // The repository is the test-only localhost one: take it out again in the
  // body, while the app's providers are alive (a teardown runs after the
  // widget tree is gone and the write queue closed), also when a step throws.
  // Plugins installed from it stay installed.
  var testOk = false;
  try {
    final prepared = await services.held
        .prepareFromRepo(repoId, 'audius')
        .result;
    final held = switch (prepared) {
      Ok(:final value) => value,
      Err(:final error) => throw TestFailure(
        'Audius package not ready: $error',
      ),
    };
    final installed = await c
        .read(pluginActionsProvider)
        .installer
        .install(held.token);
    if (installed is! Installed) {
      throw TestFailure('Audius install ended as ${installed.runtimeType}');
    }
    final installId = held.installId;

    // ---- 2. search ----
    final key = (installId: installId, query: 'Blinding Lights');
    final sub = c.listen(onlineSourceSearchProvider(key), (_, _) {});
    addTearDown(sub.close);
    await app.pumpUntil(
      () {
        final v = c.read(onlineSourceSearchProvider(key));
        if (v is SearchFailed) {
          throw TestFailure('live search failed: ${v.failure.kind.name}');
        }
        return v is SearchResults;
      },
      what: 'Audius results',
      timeout: const Duration(seconds: 60),
    );
    final view = c.read(onlineSourceSearchProvider(key)) as SearchResults;
    final cards = playQueueCards(view.sections);
    expect(cards.length, greaterThanOrEqualTo(2));

    // ---- 3. play the first result, seek once, next once ----
    final controller = c.read(playerControllerProvider);
    PlaybackPosition? lastPos;
    final posSub = controller.position.listen((p) => lastPos = p);
    addTearDown(posSub.cancel);
    // Track-level failures (a gated Audius result) are allowed and logged;
    // source-, network- and `remote` skips fail the run.
    final notices = <PlaybackNotice>[];
    final noticeSub = controller.notices.listen(notices.add);
    addTearDown(noticeSub.cancel);
    Duration pos() => lastPos?.position ?? Duration.zero;
    Object? now() => c.read(nowPlayingProvider).value?.entryId;
    // The position of the CURRENT entry only: a position event of the entry
    // that just ended must not count for the next one.
    bool sounding(Object? notEntry, Duration atLeast) {
      final entry = now();
      return entry != null &&
          entry != notEntry &&
          lastPos?.entryId == entry &&
          pos() >= atLeast;
    }

    const wait = Duration(seconds: 60);
    final tapped = Stopwatch()..start();
    final result = await OnlinePlayAction(
      writer: c.read(onlineTrackWriterProvider),
      requests: c.read(playRequestsProvider.notifier),
      commands: c.read(playbackCommandsProvider),
    ).playFrom(installId, 'Audius', cards, 0);
    expect(result, OnlinePlayResult.played);
    await app.pumpUntil(
      () => sounding(null, const Duration(milliseconds: 1)),
      what: 'the first sound',
      timeout: wait,
    );
    final firstByteMs = tapped.elapsedMilliseconds;
    final firstEntry = now();
    final flags = spy.spy?.opens.firstOrNull?.vbrFlags;
    note(
      'VBR header flags: '
      '${flags == null ? 'none' : '0x${flags.toRadixString(16)} '
                '(frames ${flags & 1 != 0}, bytes ${flags & 2 != 0}, '
                'TOC ${flags & 4 != 0}, quality ${flags & 8 != 0})'}; '
      'hook read-back demuxer-lavf-o: $hookReads; '
      'demuxer-max-bytes: $capReads',
    );
    expect(
      capReads.isNotEmpty &&
          capReads.every((v) => double.tryParse(v) == 524288),
      isTrue,
      reason: 'the per-file cap must be 512 KiB on every load: $capReads',
    );
    final id3 = spy.spy?.opens.firstOrNull?.id3Bytes;
    note(
      'first byte (tap -> position > 0): $firstByteMs ms; first ID3 tag: $id3 B',
    );
    note(
      'first MPEG frame VBR header: '
      '${spy.spy?.opens.firstOrNull?.vbrHeader ?? 'none (no Xing/Info/VBRI)'}',
    );
    await app.pumpUntil(
      () => sounding(null, const Duration(seconds: 20)),
      what: '20 s of audio',
      timeout: wait,
    );
    // One explicit seek to about 50 % of the first track; the engine
    // pins `usetoc=1` for mp3, so the seek must open a new proxy GET.
    final firstLength = lastPos?.duration;
    final seekTo =
        firstLength != null && firstLength > const Duration(seconds: 40)
        ? firstLength ~/ 2
        : pos() + const Duration(seconds: 30);
    final getsBeforeSeek = proxyGets.length;
    final cacheState = <String>[];
    for (final p in const [
      'demuxer-cache-duration',
      'demuxer-cache-time',
      'cache-buffering-state',
    ]) {
      try {
        cacheState.add('$p=${await native!.getProperty(p)}');
      } on Object catch (e) {
        cacheState.add('$p=<${e.runtimeType}>');
      }
    }
    note('before the seek: ${cacheState.join(' ')}');
    final seekClock = Stopwatch()..start();
    await controller.seek(seekTo);
    await app.pumpUntil(
      () => sounding(null, seekTo + const Duration(seconds: 2)),
      what: 'audio after the seek',
      timeout: const Duration(seconds: 40),
    );
    final seekGets = proxyGets.skip(getsBeforeSeek).toList();
    final total = seekGets.isEmpty ? 0 : seekGets.first.total;
    note(
      'seek to $seekTo of ${firstLength ?? '?'} -> sound after '
      '${seekClock.elapsedMilliseconds} ms; proxy GETs after the seek '
      '(start/length): ${seekGets.map((g) => '${g.start}/${g.length}').join(', ')}'
      '; new GET at >= 40 % and > 64 KiB: '
      '${total > 0 && seekGets.any((g) => g.start >= total * 0.4 && g.length > 64 * 1024)}',
    );
    expect(
      seekGets,
      isNotEmpty,
      reason: 'the seek must open a new proxy GET (usetoc=1 pinned for mp3)',
    );
    lastPos = null;
    final nextClock = Stopwatch()..start();
    await controller.next();
    await app.pumpUntil(
      () => sounding(firstEntry, const Duration(milliseconds: 1)),
      what: 'the next track',
      timeout: wait,
    );
    // Not the gap between two tracks: the time from the tap on next to sound.
    note(
      'next pressed -> new entry sounding: ${nextClock.elapsedMilliseconds} ms',
    );
    await app.pumpUntil(
      () => sounding(firstEntry, const Duration(seconds: 3)),
      what: '3 s of the next track',
      timeout: const Duration(seconds: 40),
    );

    // The natural hand-over gap: let the second track end and time the third.
    final secondEntry = now();
    final length = lastPos?.duration;
    if (cards.length >= 3 &&
        length != null &&
        length > const Duration(seconds: 10)) {
      const tail = Duration(seconds: 3);
      final clock = Stopwatch()..start();
      await controller.seek(length - tail);
      await app.pumpUntil(
        () => sounding(secondEntry, const Duration(milliseconds: 1)),
        what: 'the third track after the natural end of the second',
        timeout: wait,
      );
      // Seek latency and position-tick resolution are inside this number.
      note(
        'natural hand-over: seek ${tail.inSeconds} s before the end -> third '
        'track sounding ${clock.elapsedMilliseconds} ms; gap about '
        '${clock.elapsedMilliseconds - tail.inMilliseconds} ms',
      );
    } else {
      note('natural hand-over not measured (needs 3 cards and a known length)');
    }
    await controller.pause();
    var trackLevel = 0;
    var unplayableRemote = 0;
    final bad = <String>[];
    for (final n in notices) {
      switch (n) {
        case TrackFailed(:final cause, :final code)
            when cause == RemoteFailureCause.gone:
          trackLevel++;
          note('track-level notice: TrackFailed cause=gone code=$code');
        case TrackSkipped(:final reason, :final count)
            when reason == UnplayableReason.remote:
          unplayableRemote += count;
          bad.add('TrackSkipped(remote) x$count');
        default:
          bad.add(n.runtimeType.toString());
      }
    }
    note(
      'notices: ${notices.length}; track-level TrackFailed $trackLevel; '
      'Unplayable(remote) skips $unplayableRemote; other: $bad',
    );
    expect(
      bad,
      isEmpty,
      reason: 'a source-level, network-level or remote-skip notice was shown',
    );

    // ---- 4. time the 200-row play-window upsert (last step) ----
    // The write `OnlinePlayAction.playFrom` does for a play window: the same
    // `OnlineTrackWriter.upsertCards`, from the app's own provider.
    const songs = [
      ('Shape of You', 'Ed Sheeran'),
      ('Blinding Lights', 'The Weeknd'),
      ('Someone Like You', 'Adele'),
      ('Bad Guy', 'Billie Eilish'),
      ('Uptown Funk', 'Mark Ronson'),
    ];
    final synthetic = [
      for (var n = 0; n < 200; n++)
        OnlineCard(
          kind: OnlineCardKind.track,
          id: 'kanaru-it-upsert-$n',
          title: songs[n % songs.length].$1,
          artist: songs[n % songs.length].$2,
          duration: Duration(milliseconds: 180000 + n * 1000),
        ),
    ];
    final writer = c.read(onlineTrackWriterProvider);
    var coldMs = 0;
    var warmMs = 0;
    var bodyOk = false;
    try {
      final coldClock = Stopwatch()..start();
      await writer.upsertCards(installId, synthetic);
      coldMs = coldClock.elapsedMilliseconds;
      final warmClock = Stopwatch()..start();
      await writer.upsertCards(installId, synthetic);
      warmMs = warmClock.elapsedMilliseconds;
      note('200-row upsert: cold $coldMs ms, warm $warmMs ms');
      bodyOk = true;
    } finally {
      // No run leaves junk in the device's app data. Rows only: the plugin's
      // source row is the Audius install's own and stays. The tracks FK is
      // ON DELETE RESTRICT, so a referenced row makes the delete throw.
      final db = c.read(appDatabaseProvider);
      final sourceId = (await (db.select(
        db.sources,
      )..where((s) => s.root.equals(installId))).getSingle()).id;
      Future<int> remaining() async =>
          (await (db.select(db.tracks)..where(
                    (t) =>
                        t.sourceId.equals(sourceId) &
                        t.locator.like('kanaru-it-upsert-%'),
                  ))
                  .get())
              .length;
      try {
        final removed =
            await (db.delete(db.tracks)..where(
                  (t) =>
                      t.sourceId.equals(sourceId) &
                      t.locator.like('kanaru-it-upsert-%'),
                ))
                .go();
        note('synthetic rows removed: $removed');
      } catch (e) {
        // Never hide the failure of the body above.
        note('synthetic rows cleanup failed: $e');
        if (bodyOk) rethrow;
      }
      if (bodyOk) {
        expect(
          await remaining(),
          0,
          reason: 'synthetic upsert rows were left behind',
        );
      }
    }
    testOk = true;
  } finally {
    try {
      final removed = await services.repos.remove(repoId);
      if (removed == RepoRemoveResult.failed) {
        final msg =
            'the test repository $_servedRepository could not be removed';
        if (testOk) throw TestFailure(msg);
        note(msg);
      }
    } on TestFailure {
      rethrow;
    } on Object catch (e) {
      final msg = 'removing the test repository failed: $e';
      if (testOk) throw TestFailure(msg);
      note(msg);
    }
  }
}
