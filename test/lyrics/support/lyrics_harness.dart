import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/lyrics/data/lyrics_parse_jobs.dart'
    show IsolateRunner;
import 'package:hilody/src/lyrics/state/lyrics_choice_commands.dart';
import 'package:hilody/src/lyrics/state/lyrics_reader_provider.dart';
import 'package:hilody/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/source_lyrics_port_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/player_ready.dart';

import '../../database/support/test_db.dart';
import '../../support/memory_settings_store.dart';
import '../../support/player_phase_override.dart';
import '../../plugins/data/store_test_support.dart';
import '../../plugins/domain/plugin_test_support.dart';
import 'fake_local_lyrics_reader.dart';
import 'fake_plugin_runner.dart';
import 'fake_source_lyrics.dart';
import 'online_lookup_rig.dart' show ManualTimer;
import '../../support/test_app_paths.dart';

/// A resolver whose answers the test sets; ids without an entry resolve to a
/// local file `/m/<id>.flac`.
class FakeResolver implements PlayableResolver {
  final answers = <TrackId, Playable>{};
  int calls = 0;

  @override
  Future<Map<TrackId, Playable>> resolve(List<TrackId> ids) async {
    calls++;
    return {
      for (final id in ids)
        id: answers[id] ?? LocalFile('/m/${id.value}.flac', null),
    };
  }
}

/// A container over an in-memory database, a fake reader and a fake resolver.
class LyricsHarness {
  LyricsHarness({
    List<Override> extra = const [],
    PlayerPhase phase = PlayerPhase.ready,
    int? runnerSlots,
    Stream<NowPlaying>? nowPlayingStream,
    IsolateRunner? parseRunner,
  }) : runner = FakePluginRunner(slots: runnerSlots) {
    db = openTestDb();
    _overrides = [
      appDatabaseProvider.overrideWithValue(db),
      extensionRegistryProvider.overrideWithValue(
        ExtensionRegistry()..install(const [OnlineExtension()]),
      ),
      settingsStoreProvider.overrideWithValue(settings),
      localLyricsReaderProvider.overrideWithValue(reader),
      playableResolverProvider.overrideWithValue(resolver),
      playerPhaseOverride(phase),
      appPathsProvider.overrideWithValue(
        TestAppPaths.single(Directory.systemTemp),
      ),
      pluginRunnerProvider.overrideWithValue(runner),
      sourceLyricsPortProvider.overrideWithValue(sourceLyrics),
      nowPlayingProvider.overrideWith(
        (ref) => nowPlayingStream ?? _nowPlayingStream(),
      ),
      lookupDebounceProvider.overrideWithValue(Duration.zero),
      lookupTimerProvider.overrideWithValue((after, run) {
        if (after == Duration.zero) return Timer(after, run);
        final timer = ManualTimer(after, run);
        _born[timer] = clock;
        lookupTimers.add(timer);
        return timer;
      }),
      lyricsWakeTimerProvider.overrideWithValue((after, run) {
        final timer = ManualTimer(after, run);
        _born[timer] = clock;
        wakeTimers.add(timer);
        return timer;
      }),
      lyricsParseRunnerProvider.overrideWithValue(
        parseRunner ?? <R>(f) async => await f(),
      ),
      lyricsClockProvider.overrideWithValue(() => clock.millisecondsSinceEpoch),
      onlineRandomProvider.overrideWithValue(() => 0),
      ...extra,
    ];
    container = ProviderContainer(overrides: _overrides);
  }

  late final List<Override> _overrides;

  /// A second container over the same database, reader, resolver and runner:
  /// what a later app run sees (nothing of the first one's memory).
  ProviderContainer newContainer() => ProviderContainer(overrides: _overrides);

  late final AppDatabase db;
  late final ProviderContainer container;
  final settings = MemorySettingsStore();
  final reader = FakeLocalLyricsReader();
  final resolver = FakeResolver();
  final FakePluginRunner runner;

  /// The `lyrics` scripts of streaming plugins.
  final sourceLyrics = FakeSourceLyrics();

  /// The timers the lookups armed that are not zero (the restart of an idle
  /// job); fire them by hand.
  final lookupTimers = <ManualTimer>[];

  /// The wake-up timers the resolution armed; fire them by hand.
  final wakeTimers = <ManualTimer>[];

  /// What the player publishes; [play] makes a track "playing". A listener
  /// that comes later still gets the last value.
  final nowPlaying = StreamController<NowPlaying>.broadcast();
  NowPlaying? _lastNowPlaying;

  Stream<NowPlaying> _nowPlayingStream() => Stream.multi((out) {
    final last = _lastNowPlaying;
    if (last != null) out.add(last);
    final sub = nowPlaying.stream.listen(out.add);
    out.onCancel = sub.cancel;
  });

  final _born = <ManualTimer, DateTime>{};

  /// Lets [span] pass in one-second steps: the clock moves, and every timer
  /// of the lookups and of the wake-ups whose time has come fires, as in the
  /// app.
  Future<void> advance(Duration span) async {
    final end = clock.add(span);
    while (clock.isBefore(end)) {
      clock = clock.add(const Duration(seconds: 1));
      for (final t in [...wakeTimers, ...lookupTimers]) {
        final born = _born[t];
        if (t.isActive && born != null && !born.add(t.after).isAfter(clock)) {
          t.fire();
        }
      }
      for (var i = 0; i < 4; i++) {
        await pumpEventQueue();
      }
    }
  }

  /// Like [advance], for long spans: when no timer is due within the next
  /// second the clock jumps to the next due timer (or to the end), then the
  /// timers fire and the queue is pumped as in [advance].
  Future<void> advanceFar(Duration span) async {
    final end = clock.add(span);
    // Work that is still on its way (a read, a record) may register a timer a
    // few turns later: leap to the end only after quiet seconds.
    var quiet = 0;
    while (clock.isBefore(end)) {
      DateTime? due;
      for (final t in [...wakeTimers, ...lookupTimers]) {
        final born = _born[t];
        if (!t.isActive || born == null) continue;
        final at = born.add(t.after);
        if (due == null || at.isBefore(due)) due = at;
      }
      var next = clock.add(const Duration(seconds: 1));
      if (due != null && due.isAfter(next)) next = due;
      if (due == null) {
        if (++quiet > 5) next = end;
      } else {
        quiet = 0;
      }
      if (next.isAfter(end)) next = end;
      clock = next;
      for (final t in [...wakeTimers, ...lookupTimers]) {
        final born = _born[t];
        if (t.isActive && born != null && !born.add(t.after).isAfter(clock)) {
          t.fire();
        }
      }
      for (var i = 0; i < 4; i++) {
        await pumpEventQueue();
      }
    }
  }

  /// The time of the lyrics code; move it to cross a backoff or a retry.
  DateTime clock = DateTime.utc(2026, 11, 23, 12);
  int _plugins = 0;
  int _sources = 0;
  int? _source;

  Future<void> dispose() async {
    container.dispose();
    await nowPlaying.close();
    await db.close();
  }

  /// Adds a track and returns its id.
  Future<TrackId> addTrackRow(
    String locator, {
    String? lrcLocator,
    String? lrcRevision,
  }) async {
    _source ??= await addSource(db, name: 'm${_sources++}');
    final id = await addTrack(db, _source!, locator: locator);
    if (lrcLocator != null) {
      await db
          .into(db.trackDetails)
          .insert(
            TrackDetailsCompanion.insert(
              trackId: Value(id),
              lrcLocator: Value(lrcLocator),
              lrcRevision: Value(lrcRevision),
            ),
          );
    }
    return TrackId(id);
  }

  /// Adds a track tagged [title] by `Artist`, 200 s.
  Future<TrackId> addSongRow(String locator, {String title = 'Song'}) async {
    final id = await addTrackRow(locator);
    await (db.update(db.tracks)..where((t) => t.id.equals(id.value))).write(
      TracksCompanion(
        title: Value(title),
        artist: const Value('Artist'),
        durationMs: const Value(200000),
      ),
    );
    return id;
  }

  /// Makes [id] the loaded track; [playing] false is "loaded, paused" (a
  /// track restored at app start, or one skipped to while paused).
  void play(TrackId id, {int entryId = 1, bool playing = true}) {
    final entry = NowPlaying(entryId: entryId, trackId: id, playing: playing);
    _lastNowPlaying = entry;
    nowPlaying.add(entry);
  }

  /// Installs a lyrics plugin [name] and returns its install id; [fromRepo]
  /// false installs it from a file.
  Future<String> installLyrics(
    String name, {
    Map<String, Object?>? config,
    bool fromRepo = true,
    bool wordTimed = false,
  }) async {
    final n = ++_plugins;
    final manifest = validManifest();
    if (wordTimed) manifest['lyrics'] = {'wordTimed': true};
    (manifest['metadata']! as Map<String, Object?>)['name'] = name;
    if (config != null) manifest['config'] = config;
    await container
        .read(pluginRowsProvider)
        .installOrRevive(
          testInstallId(n),
          draftOf(packageOf(manifest, const {})),
          fromRepo
              ? PluginSource.repo('https://r.example.com/p.json', 'repo$n')
              : const PluginSource.file('demo.zip'),
        );
    return testInstallId(n);
  }

  /// Installs a streaming plugin [name] whose manifest declares `lyrics`
  /// (unless [lyrics] is false) and returns its install id.
  Future<String> installStreamingSource(
    String name, {
    bool lyrics = true,
    bool wordTimed = false,
  }) async {
    final n = ++_plugins;
    final manifest = streamingManifest(
      script: {
        'music.search': 'search.js',
        'music.stream': 'stream.js',
        if (lyrics) 'music.lyrics': 'lyrics.js',
      },
    );
    (manifest['metadata']! as Map<String, Object?>)['name'] = name;
    if (wordTimed) manifest['lyrics'] = {'wordTimed': true};
    await container
        .read(pluginRowsProvider)
        .installOrRevive(
          testInstallId(n),
          draftOf(packageOf(manifest, const {'src/stream.js': 'x'})),
          PluginSource.repo('https://r.example.com/p.json', 'repo$n'),
        );
    return testInstallId(n);
  }

  /// Adds a remote track [itemId] of the streaming plugin [installId], tagged
  /// [title] by `Artist`, 200 s; the resolver says it has no local file.
  Future<TrackId> addRemoteSong(
    String installId,
    String itemId, {
    String title = 'Song',
  }) async {
    final source = await addSource(
      db,
      kind: SourceKind.plugin,
      root: installId,
      name: 'remote${_sources++}',
    );
    final id = await addTrack(
      db,
      source,
      locator: itemId,
      status: TrackStatus.remote,
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      TracksCompanion(
        title: Value(title),
        artist: const Value('Artist'),
        durationMs: const Value(200000),
      ),
    );
    resolver.answers[TrackId(id)] = const Unplayable(UnplayableReason.remote);
    return TrackId(id);
  }

  /// Runs the event loop until [done] holds.
  // reuse-ok: test-settle-def: a bounded microtask poll over pumpEventQueue (no real time, no fake clock), not a real-time wait
  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await pumpEventQueue();
    }
    expect(done(), isTrue, reason: 'condition not reached');
  }
}
