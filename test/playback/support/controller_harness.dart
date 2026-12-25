import 'dart:async';
import 'dart:math';

import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/db_song_speed_store.dart';
import 'package:hilody/src/playback/domain/song_speed_store.dart';
import 'package:hilody/src/playback/data/db_track_title_lookup.dart';
import 'package:hilody/src/playback/domain/track_title_lookup.dart';
import 'package:hilody/src/playback/data/playable_resolver.dart';
import 'package:hilody/src/playback/data/queue_repository.dart';
import 'package:hilody/src/playback/data/start_guard.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/local_file_check.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_focus.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_duration_store.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/data/play_log_writer.dart';
import 'package:hilody/src/playback/data/remote_duration_writer.dart';
import 'package:hilody/src/playback/state/listen_recorder.dart';
import 'package:hilody/src/playback/state/player_controller.dart';

import 'package:flutter_test/flutter_test.dart' show pumpEventQueue;

import '../../database/support/test_db.dart';
import '../../support/memory_settings_store.dart';
import 'fake_audio_engine.dart';
import 'fake_remote_playback.dart';

/// English sample titles of the remote rows.
const remoteTitles = [
  'Shape of You',
  'Blinding Lights',
  'Levitating',
  'Bad Guy',
  'Uptown Funk',
  'Someone Like You',
];

class FakeFocus implements PlaybackFocus {
  bool grant = true;

  /// When set, `activate` never completes (a hung platform call).
  bool hang = false;

  /// When set, `activate` awaits and returns this future.
  Future<bool>? gate;
  int activations = 0;
  int deactivations = 0;

  @override
  Future<bool> activate() async {
    activations++;
    if (gate != null) return gate!;
    if (hang) return Completer<bool>().future;
    return grant;
  }

  @override
  Future<void> deactivate() async => deactivations++;
}

const ctx = PlayContext(PlayContextKind.songs);

/// A controller on an in-memory database with a fake engine.
class Harness {
  Harness._(this.db, this.engine, this.focus, this.settings, this.tracks);

  final AppDatabase db;
  FakeAudioEngine engine;
  final FakeFocus focus;
  final MemorySettingsStore settings;
  final List<TrackId> tracks;
  late PlayerController c;
  final notices = <PlaybackNotice>[];
  int engineCreations = 0;
  int now = 1000;

  /// The sleep fade's tick factory; a test fires the ticks by hand.
  final ticker = ManualTicker();

  /// The one-shot timers bounding `failureOf`; a test fires them by hand.
  final failureTicker = ManualTicker();

  /// The stall check's 1 s ticker and monotonic clock (ms); a test moves
  /// the clock with [advanceStall].
  final stallTicker = ManualTicker();
  int stallMs = 0;

  /// The loading state's one-shot timers (0.5 s and 10 s); a test fires them
  /// by hand with `fireFor`.
  final loadingTicker = ManualTicker();

  /// The recorder's monotonic clock; tests advance it with the ticks.
  Duration mono = Duration.zero;

  static Future<Harness> create({
    int tracks = 6,
    SongSpeedStore? songSpeeds,
    AudioEngine? playbackEngine,
    Duration focusTimeout = const Duration(seconds: 2),
    PlayableResolver Function(PlayableResolver real)? wrapResolver,

    /// Wraps the title lookup (a test holds a read open with it).
    TrackTitleLookup Function(TrackTitleLookup real)? wrapTitles,

    /// Runs after the tracks exist and before the controller is made: put a
    /// saved session in the database and settings here.
    Future<void> Function(Harness h)? prepare,

    /// The port for plugin rows; null = the default (remote rows cannot play).
    RemotePlayback? remote,

    /// Plugin rows `r0..` of install [installId], in front of the [tracks]
    /// local ones in `h.tracks` (so `[R0, R1, L2, L3]` is two and two).
    int remoteTracks = 0,
    String installId = 'inst-1',
    int? remoteDurationMs = 200000,

    /// Where measured remote lengths go; null = the real writer on [db].
    RemoteDurationStore? durations,

    /// Asked before a play replaces the queue; null = no guard. Gets the
    /// harness, so it can read its database.
    StartGuard Function(Harness h)? startGuard,

    /// The platform has a system volume (Android): the engine level is 100
    /// unless the own-volume setting is on.
    bool systemVolume = false,

    /// Replaces the listen recorder (tests spy on `observe` with it).
    ListenRecorder Function(Harness h)? makeListens,

    /// Replaces the queue repository (tests hold DB writes open with it).
    QueueRepository Function(AppDatabase db)? makeRepo,

    /// Asked about a local file that failed to open; null = it is there.
    LocalFileCheck? fileCheck,
  }) async {
    final db = openTestDb();
    final ids = <TrackId>[];
    if (remoteTracks > 0) {
      final plugin = await addSource(
        db,
        kind: SourceKind.plugin,
        name: 'Source',
        root: installId,
      );
      for (var i = 0; i < remoteTracks; i++) {
        final id = await addTrack(
          db,
          plugin,
          locator: 'r$i',
          title: remoteTitles[i % remoteTitles.length],
          status: TrackStatus.remote,
        );
        await db.customStatement(
          'UPDATE tracks SET duration_ms = ${remoteDurationMs ?? 'NULL'} '
          'WHERE id = $id',
        );
        ids.add(TrackId(id));
      }
    }
    final src = await addSource(db, root: '/music');
    await addMount(db, src, root: '/music');
    for (var i = 0; i < tracks; i++) {
      ids.add(
        TrackId(await addTrack(db, src, locator: 't$i.mp3', title: 'T$i')),
      );
    }
    final h = Harness._(
      db,
      FakeAudioEngine(),
      FakeFocus(),
      MemorySettingsStore(),
      ids,
    );
    h._songSpeeds = songSpeeds ?? DbSongSpeedStore(db);
    h._playbackEngine = playbackEngine;
    h._wrapResolver = wrapResolver;
    h._wrapTitles = wrapTitles;
    h._focusTimeout = focusTimeout;
    h._remote = remote;
    h._durations = durations;
    h._startGuard = startGuard?.call(h);
    h._systemVolume = systemVolume;
    h._makeListens = makeListens;
    h._makeRepo = makeRepo;
    h._fileCheck = fileCheck;
    await prepare?.call(h);
    h._makeController();
    return h;
  }

  PlayableResolver Function(PlayableResolver real)? _wrapResolver;
  TrackTitleLookup Function(TrackTitleLookup real)? _wrapTitles;
  Duration _focusTimeout = const Duration(seconds: 2);
  RemotePlayback? _remote;
  RemoteDurationStore? _durations;
  StartGuard? _startGuard;
  bool _systemVolume = false;
  ListenRecorder Function(Harness h)? _makeListens;
  QueueRepository Function(AppDatabase db)? _makeRepo;
  LocalFileCheck? _fileCheck;

  late final SongSpeedStore _songSpeeds;
  AudioEngine? _playbackEngine;

  void _makeController() {
    final real = _remote == null
        ? LocalPlayableResolver(db)
        : LocalPlayableResolver(db, remote: _remote!);
    c = PlayerController(
      repo: _makeRepo?.call(db) ?? QueueRepository(db),
      resolver: _wrapResolver == null ? real : _wrapResolver!(real),
      settings: settings,
      songSpeeds: _songSpeeds,
      engineFactory: () {
        engineCreations++;
        return _playbackEngine ?? engine;
      },
      focus: focus,
      titles: _wrapTitles == null
          ? DbTrackTitleLookup(db)
          : _wrapTitles!(DbTrackTitleLookup(db)),
      listens:
          _makeListens?.call(this) ??
          ListenRecorder(
            writer: PlayLogWriter(db),
            deviceId: () => 'test-device',
            wallClock: () => now,
            monotonic: () => mono,
          ),
      clock: () => now,
      periodic: ticker.call,
      random: Random(7),
      focusTimeout: _focusTimeout,
      remote: _remote ?? const NoRemotePlayback(),
      durations: _durations ?? RemoteDurationWriter(db),
      startGuard: _startGuard,
      systemVolume: _systemVolume,
      oneShot: failureTicker.call,
      stallTicker: stallTicker.call,
      loadingTimer: loadingTicker.call,
      monotonicMs: () => stallMs,
      fileCheck: _fileCheck ?? (_) async => LocalFileState.found,
    );
    c.notices.listen(notices.add);
  }

  /// A new controller and engine on the same database and settings, as after
  /// a restart of the app. The old controller is disposed.
  Future<void> restart() async {
    await c.dispose();
    engine = FakeAudioEngine();
    engineCreations = 0;
    notices.clear();
    _makeController();
  }

  /// Moves the stall clock by [by] and fires the ticker once, then lets the
  /// chain run what the tick queued.
  Future<void> advanceStall(Duration by) async {
    stallMs += by.inMilliseconds;
    stallTicker.fire();
    await settle();
  }

  Future<void> close() async {
    await c.dispose();
    await db.close();
  }

  /// Plays all tracks from [start].
  Future<void> play({int start = 0, bool shuffle = false}) =>
      c.playTracks(tracks, startIndex: start, shuffle: shuffle, context: ctx);

  /// Waits for the reconcile after the commands made so far.
  Future<void> settle() async {
    await c.settled();
    await pumpTicks();
  }

  Future<void> pumpTicks() async {
    await pumpEventQueue(times: 5);
    await c.settled();
  }

  Future<void> markMissing(TrackId id) => db.customStatement(
    "UPDATE tracks SET status = '${TrackStatus.missing}', missing_since = 1 WHERE id = ${id.value}",
  );

  /// Plays all tracks from [start] with nobody having asked for that song (an
  /// AI tool's list): a failure of it is skipped, not stopped on.
  Future<void> playUnasked({int start = 0}) =>
      c.playTracksForTool(tracks, startIndex: start, contextLabel: 'test');

  /// Indexes into [tracks] in play order.
  List<int> order() => [
    for (final i in c.queueState.items) i.trackId.value - tracks.first.value,
  ];

  EngineToken get loadedToken => engine.loads.last.token;

  /// Stream URI of plugin row [i] (`r$i`).
  Uri remoteUri(int i, {String installId = 'inst-1'}) =>
      fakeRemoteUri(installId, 'r$i');
}

/// Counts and records every `observe` call on a [ListenRecorder].
class SpyListenRecorder extends ListenRecorder {
  SpyListenRecorder({
    required super.writer,
    required super.deviceId,
    super.wallClock,
    super.monotonic,
  });

  int observeCalls = 0;
  final List<ListenObservation?> observed = [];

  @override
  void observe(ListenObservation? o) {
    observeCalls++;
    observed.add(o);
    super.observe(o);
  }
}

/// Counts `resolve` calls.
class CountingResolver implements PlayableResolver {
  CountingResolver(this.inner);
  final PlayableResolver inner;
  int calls = 0;

  @override
  Future<Map<TrackId, Playable>> resolve(List<TrackId> ids) {
    calls++;
    return inner.resolve(ids);
  }
}

/// A tick factory with no real time: [fire] runs the callback of every timer
/// that is still active.
class ManualTicker {
  final List<_ManualTimer> _timers = [];

  /// Timers made and not cancelled.
  int get active => _timers.where((t) => t.isActive).length;

  Timer call(Duration interval, void Function() onTick) {
    final timer = _ManualTimer(onTick, interval);
    _timers.add(timer);
    return timer;
  }

  /// Every timer made, with its length and whether it was cancelled.
  List<({Duration length, bool cancelled})> get made => [
    for (final t in _timers) (length: t.length, cancelled: !t.isActive),
  ];

  /// Runs the callback of every active timer of [length].
  void fireFor(Duration length) {
    for (final t in List.of(_timers)) {
      if (t.isActive && t.length == length) t.onTick();
    }
  }

  /// Runs the callbacks of timers already cancelled (a timer that was due
  /// just before it was cancelled); they must do nothing.
  void fireCancelled() {
    for (final t in List.of(_timers)) {
      if (!t.isActive) t.onTick();
    }
  }

  void fire() {
    for (final t in List.of(_timers)) {
      if (t.isActive) t.onTick();
    }
  }
}

class _ManualTimer implements Timer {
  _ManualTimer(this.onTick, [this.length = Duration.zero]);
  final void Function() onTick;
  final Duration length;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;

  @override
  void cancel() => _active = false;
}
