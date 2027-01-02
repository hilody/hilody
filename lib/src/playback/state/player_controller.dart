import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, listEquals;
import 'package:logging/logging.dart';

import '../../media/domain/play_context.dart';
import '../../media/domain/track_id.dart';
import '../../platform/domain/setting.dart';
import '../../platform/domain/settings_store.dart';
import '../data/chosen_version_resolver.dart';
import '../data/local_copy_resolver.dart';
import '../data/queue_repository.dart';
import '../data/start_guard.dart';
import '../domain/audio_engine.dart';
import '../domain/local_file_check.dart';
import '../domain/play_failure.dart';
import '../domain/cleanup_kind.dart';
import '../domain/remote_duration_store.dart';
import '../domain/remote_origin.dart';
import '../domain/remote_playback.dart';
import '../domain/removed_queue_entry.dart';
import '../domain/replaced_queue.dart';
import '../domain/now_playing.dart';
import '../domain/play_intent.dart';
import '../domain/playable.dart';
import '../domain/playback_commands.dart';
import '../domain/playback_focus.dart';
import '../domain/track_title_lookup.dart';
import '../domain/playback_notice.dart';
import '../domain/playback_settings.dart';
import '../domain/playback_speed.dart';
import '../domain/playback_loading.dart';
import '../domain/playback_views.dart';
import '../domain/sleep_stop_policy.dart';
import '../domain/song_speed_store.dart';
import '../domain/queue_logic.dart' hide remove, move, undo, enqueue;
import '../domain/queue_logic.dart' as q show remove, move, undo, enqueue;
import '../../foundation/async/serial_chain.dart';
import 'listen_recorder.dart';
import 'position_saver.dart';
import 'replay_stream.dart';
import 'session_restore.dart';

part 'player_controller_cut.dart';
part 'player_controller_events.dart';
part 'player_controller_failure.dart';
part 'player_controller_loading.dart';
part 'player_controller_play_fade.dart';
part 'player_controller_reconcile.dart';
part 'player_controller_remote.dart';
part 'player_controller_session.dart';
part 'player_controller_speed.dart';
part 'player_controller_stall.dart';
part 'player_controller_sleep.dart';
part 'player_controller_sleep_fade.dart';
part 'player_controller_silence.dart';

final _log = Logger('PlayerController');

/// The player: one serial command chain that owns the queue, the play intent
/// and the engine. Every command updates memory (after the database accepted
/// it), then one reconcile per burst of commands makes the engine match.
///
/// Commands from the UI, media controls and engine events all go through the
/// same chain, in call order. A command's future completes after validation
/// and persistence, never after the engine has loaded anything.
class PlayerController implements PlaybackCommands {
  PlayerController({
    required this._repo,
    required this._resolver,
    required this._settings,
    required this._engineFactory,
    required this._focus,
    required this._titles,
    required this._listens,
    int Function()? clock,

    /// Makes the periodic timer of the sleep fade; tests drive it by hand.
    Timer Function(Duration, void Function())? periodic,
    Random? random,
    this._keys = const KeyGen(),
    this._focusTimeout = const Duration(seconds: 2),
    this._disposeBound = const Duration(seconds: 5),
    this._remote = const NoRemotePlayback(),
    this._durations = const NoRemoteDurationStore(),

    /// Asked after a local file failed to open: is it still there?
    this._fileCheck = _fileFound,
    this._songSpeeds = const NoSongSpeedStore(),

    /// Asked before a play replaces the queue; null = every play goes through.
    this._startGuard,

    /// Makes the one-shot timer that bounds the port's answer after a remote
    /// entry failed; tests fire it by hand.
    Timer Function(Duration, void Function())? oneShot,

    /// Makes the 1 s ticker of the stall check, and the monotonic clock its
    /// progress is measured on; tests drive both by hand.
    Timer Function(Duration, void Function())? stallTicker,
    int Function()? monotonicMs,

    /// Makes the one-shot timers of the loading state (0.5 s, 10 s); tests
    /// fire them by hand.
    Timer Function(Duration, void Function())? loadingTimer,

    /// The platform has a system volume (Android): the engine level is then
    /// 100, and the user's level only counts while the own-volume setting is
    /// on. Wired from `systemAudioProvider.available` by
    /// `playerControllerProvider`.
    this._systemVolume = false,
  }) : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
       _oneShot = oneShot ?? Timer.new,
       _loadingTimer = loadingTimer ?? Timer.new,
       _stallTicker = stallTicker ?? ((d, f) => Timer.periodic(d, (_) => f())),
       _mono = monotonicMs ?? _stopwatchMs(),
       _periodic = periodic ?? ((d, f) => Timer.periodic(d, (_) => f())),
       _random = random ?? Random(),
       _homeZone = Zone.current,
       _saver = PositionSaver(_settings) {
    _chain = SerialChain(onDrain: _reconcileIfDirty);
    _subs.add(_settings.changes.listen(_onSpeedSetting));
    // The saved session comes back as the first task: commands made while it
    // runs apply to the restored state.
    unawaited(
      _chain
          .run(_restore)
          .then<void>(
            (_) {},
            onError: (Object e, StackTrace st) {
              _log.warning('restore failed: $e', e, st);
              _thaw();
            },
          ),
    );
  }

  final QueueRepository _repo;
  final PlayableResolver _resolver;

  /// The keeper of local copies inside [_resolver], wrapped or not.
  LocalCopyResolver? get _copyResolver => switch (_resolver) {
    final LocalCopyResolver r => r,
    ChosenVersionResolver(inner: final LocalCopyResolver r) => r,
    _ => null,
  };
  final SettingsStore _settings;
  final AudioEngine Function() _engineFactory;
  final PlaybackFocus _focus;
  final TrackTitleLookup _titles;
  final ListenRecorder _listens;
  final PositionSaver _saver;
  final int Function() _clock;
  final Timer Function(Duration, void Function()) _periodic;
  final Random _random;
  final KeyGen _keys;
  final Duration _focusTimeout;
  final Duration _disposeBound;
  final RemotePlayback _remote;
  final RemoteDurationStore _durations;
  final LocalFileCheck _fileCheck;
  static Future<LocalFileState> _fileFound(String path) async =>
      LocalFileState.found;
  final StartGuard? _startGuard;
  final Timer Function(Duration, void Function()) _oneShot;
  final Timer Function(Duration, void Function()) _stallTicker;
  final int Function() _mono;
  final Timer Function(Duration, void Function()) _loadingTimer;
  final bool _systemVolume;

  // Loading state (see player_controller_loading.dart). [_sounding] is the
  // engine's sound; [_ldSerial] changes when a silence ends, so a late timer
  // of an older one does nothing.
  bool _sounding = false;
  bool _ldActive = false;
  bool _ldShown = false;
  bool _ldGrace = false;
  int? _ldEntry;
  int? _ldSoundedFor;
  EngineToken? _slowToldFor;
  int _ldSerial = 0;
  Timer? _ldShowTimer;
  Timer? _ldSlowTimer;

  // Stall check state (see player_controller_stall.dart).
  Timer? _stallTimer;
  int _progressAtMs = 0;
  int _stallAskMs = 0;
  Duration _progressPos = Duration.zero;
  bool _stallPending = false;

  /// A start-lost check is queued or running.
  bool _lostPending = false;

  /// The zone the controller was made in, outside every chain task. Code that
  /// may run while a task still runs and calls the chain (event handlers, a
  /// fade timer) is registered through it: the chain asserts on calls from a
  /// running task's zone (see `SerialChain`).
  final Zone _homeZone;
  late final SerialChain _chain;

  // Desired state.
  QueueState _queue = const QueueState();
  PlayIntent _intent = PlayIntent.paused;

  /// Set while a pause made because the volume reached 0 waits for the sound
  /// to come back: the entry it paused and the clock then. Cleared by every
  /// other way the intent or the entry changes (see [_publish]).
  ({int entryId, int atMs})? _silenceHold;
  PlayContext? _context;
  Duration _position = Duration.zero;

  /// Where the last seek was sent, the file it was sent to and when the
  /// guard against older position ticks ends (see [_staleAfterSeek]).
  /// [_seekFrom] is the position it left, [_seekArrived] that a tick near
  /// the target came; the deadline keeps a seek that never lands from
  /// freezing the position.
  Duration? _seekTarget;
  Duration _seekFrom = Duration.zero;
  bool _seekArrived = false;

  EngineToken? _seekFile;
  int _seekDeadlineMs = 0;
  static const _seekGuard = Duration(seconds: 3);
  static const _seekLanded = Duration(seconds: 1);

  /// Target of the last seek of a remote entry until the entry has really
  /// played past it, with the file it was made on ([_unheardFile]). A first
  /// tick far beyond it means mpv could not open the target and went on where
  /// it had read (see [_jumpedAhead]). [_seekSerial] counts seeks so a check
  /// queued before a newer seek never acts on it.
  Duration? _unheardSeek;
  EngineToken? _unheardFile;
  int _seekSerial = 0;

  /// A jump check is queued or running: ticks do not count, so the jumped
  /// position is neither shown nor saved while another command holds the
  /// chain.
  bool _jumpPending = false;

  /// Past this much of the track, a "previous" button press restarts it (when
  /// the setting asks for that).
  static const _previousRestartAfter = Duration(seconds: 3);

  /// Where the next load starts. Commands set it; the live [_position] never
  /// feeds a load, so a tick of the old file cannot leak into the new one.
  Duration _startAt = Duration.zero;
  Duration? _duration;
  int _volume = 100;

  /// The level a mute (volume 0) came from; null while not muted.
  int? _volumeBeforeMute;
  bool _atEnd = false;

  /// Extra plays of the current entry still to come under a counted repeat;
  /// 0 = none. The base mode stays in `_queue.repeat` and takes over when the
  /// count runs out. Any change of the current entry ends the count.
  int _repeatTimes = 0;

  /// The entry id that [_repeatTimes] belongs to; null while stopped, ended, or
  /// empty. Updated through [_syncRepeatOwner] so one rule governs dropping and
  /// notifying when the current entry changes.
  int? _repeatEntry;

  /// Changes whenever the repeat mode or the count changes, to anything,
  /// including back to an earlier value. An undo is valid only while it has
  /// not moved since the change the undo belongs to.
  int _repeatRevision = 0;

  /// The current entry and the stopped state of the last [_publish]: a change
  /// of either moves [_repeatRevision], so an undo stays dead after the entry
  /// changed or playback stopped, even when it is back where it was.
  int? _publishedEntry;
  bool _publishedStopped = false;

  /// A restored session is held: nothing about position, current entry or
  /// context is written, and an unplayable current is not skipped. Lifted
  /// when the restored file loads or the user starts something.
  bool get restoring => _saver.frozen;
  set restoring(bool value) => _saver.frozen = value;

  // What the engine has.
  AudioEngine? _engine;
  final _subs = <StreamSubscription<Object?>>[];
  int _generation = 0;
  int _handoff = 0;
  EngineToken? _loaded;
  EngineToken? _handedNext;
  bool _loadedOk = false;
  bool _enginePlaying = false;
  bool _forceReload = false;

  /// The engine moved on to its next song by itself, and no reconcile has
  /// asked the resolver about that song yet.
  bool _movedUnasked = false;

  /// The handed next token selected by an automatic failure skip of the
  /// current load; still allowed to report its paired failure from the same
  /// load snapshot until any user jump, stop, replacement, removal, undo,
  /// generation change, or reconcile runs.
  EngineToken? _pairedFailureToken;

  /// The load a pause stopped while its loading was published (see
  /// `player_controller_loading.dart`); the reconcile empties the engine
  /// for it. Null = nothing to stop.
  EngineToken? _stopLoadOf;

  /// Audio focus was kept when the engine was emptied (pause while loading).
  bool _focusKept = false;

  /// The listen of a stopped load, kept so Play goes on with it instead of
  /// starting a second one; see [_observeListen].
  ({EngineToken token, int entryId, Duration length})? _listenAs;
  bool _dirty = false;
  bool _disposed = false;
  bool _abandoned = false;

  /// Paths of the loaded and handed-over local files (see [_fileFailureOf]).
  final Map<EngineToken, String> _localPath = {};

  /// Why songs could not play, until they open again.
  final _failures = ReplayStream<Map<TrackId, PlayFailure>>(const {});

  /// Tracks whose measured length was handed to [_durations] in this session.
  final Set<TrackId> _durationOffered = {};
  int _failuresInRow = 0;
  _SkipRun? _skipRun;

  /// The last song of the run that failed to open, and whether one of them
  /// was something other than a missing file.
  ({int entryId, String title, PlayFailure failure})? _lastFailed;
  bool _otherThanMissing = false;

  /// Playback rests on an entry after failures: nothing moves it on until the
  /// user acts.
  bool _failedStop = false;
  final Set<int> _bad = {};

  /// The entry the user asked for and that has not opened (or was seeked)
  /// since. Without a network playback does not move off it.
  int? _askedEntry;

  /// Moves on whenever a play still being looked up elsewhere must be given
  /// up: a queue entry is picked, playback is paused or stopped, the queue is
  /// cleared, or the sleep timer runs out.
  ValueListenable<int> get overrules => _overrules;
  final _overrules = ValueNotifier(0);

  /// Also for the sleep timer, whose minutes run out outside the player.
  void overrulePendingPlays() => _overrules.value++;

  /// An asked song that never opened: a failure stops on it.
  bool _stopsOn(int entryId) => entryId == _askedEntry && !_loadedOk;
  int? _savedCurrent;
  List<int> _savedRun = const [];

  // Remote entries (see player_controller_remote.dart). [_remoteUri] holds the
  // loaded and handed-over tokens only; [_blocks] the paused installs, keyed
  // by install id, and [_offline] the pause that covers every remote entry.
  final Map<EngineToken, _RemoteInfo> _remoteUri = {};

  /// Loaded and handed-over tokens that play a local copy.
  final Map<EngineToken, LocalCopy> _copyOf = {};
  final Map<RemoteOrigin, _Block> _blocks = {};
  _Block? _offline;

  /// Entries the network gave up on since the last user command and that have
  /// not opened since.
  final _lostEntries = <int>{};
  int _blockEpisode = 0;
  (int, int)? _lastBlockNotice;
  int? _reresolveEntry;

  /// Furthest position the loaded file reported since it loaded, seeked or
  /// was entered (the resume point of a cut). True while a cut check waits
  /// for the port, ticks do not count. [_cutsInRow]: cuts of one install in
  /// a row; a natural end, a user jump or a user play (Retry) resets it.
  Duration _furthest = Duration.zero;
  bool _cutChecking = false;
  ({RemoteOrigin origin, int count})? _cutsInRow;

  /// Length the source gave for the current entry while its file is not open
  /// (restore, paused browse, a load under way).
  int? _heldDurationMs;

  /// Length of the entry handed over as next, for when it becomes current.
  int? _handedDurationMs;

  /// Entries skipped on the way to the handed-over next, announced when the
  /// engine really gets there.
  List<_Skip>? _handedSkip;

  // Undo.
  UndoToken? _undo;

  // Outputs.
  final _now = ReplayStream<NowPlaying>(NowPlaying.none);
  final _openedPlaying =
      ReplayStream<({int entryId, TrackId trackId, int loadId})?>(null);
  final _view = ReplayStream<QueueView>(const QueueView());
  final _pos = ReplayStream<PlaybackPosition>(PlaybackPosition.none);
  final _transport = ReplayStream<TransportView>(const TransportView());
  final _loading = ReplayStream<PlaybackLoading>(PlaybackLoading.none);
  final _seekCtrl = StreamController<Duration>.broadcast();
  final _noticeCtrl = StreamController<PlaybackNotice>.broadcast();
  final _replacedCtrl = StreamController<ReplacedQueue>.broadcast();
  final _trackEndsCtrl = StreamController<TrackEnd>.broadcast();

  // The sleep stop policy (see player_controller_sleep.dart). [_withheldFor]
  // is the entry the reconcile last kept the next back for; the entry id is
  // used because a reload has no token yet when that is decided.
  SleepStopPolicy? _policy;
  int? _withheldFor;
  final List<TrackEnd> _pendingEnds = [];

  // The sleep fade (see player_controller_sleep_fade.dart). [_gain] scales
  // the user's volume; [_fadeGen] changes whenever a ramp ends, so a step
  // queued before that drops itself. [_restoreVolumePending]: a fade ended
  // and the engine has not yet got the user's volume back.
  double _gain = 1;
  double _fadeStartGain = 1;
  int _fadeGen = 0;
  int _fadeFromMs = 0;
  int _fadeLengthMs = 1;
  Timer? _fadeTimer;
  bool _restoreVolumePending = false;

  /// The sleep gain a command ended without the engine knowing yet. A user
  /// pause that ramps takes it over, so the level only goes down from where
  /// the sleep fade left it. Back to 1 whenever the volume is restored.
  double _sleepGainEnded = 1;

  // The play / pause fade (see player_controller_play_fade.dart). [_playGain]
  // (1 = full) is the third factor of the engine level, below 1 only in
  // `waiting`, `fadingIn` and `fadingOut`. [_playGen] changes whenever a ramp
  // or a wait starts or ends, so a timer or a queued step of an older one
  // does nothing.
  _PlayFade _playFade = _PlayFade.off;
  double _playGain = 1;
  double _playFromGain = 1;
  double _playToGain = 1;
  int _playFromMs = 0;
  int _playLengthMs = 1;
  int _playGen = 0;
  Timer? _playTimer;
  Timer? _playWaitTimer;
  int _playWaitFires = 0;
  bool _playStepQueued = false;

  /// A user pause asked for a fade-out and the reconcile has not acted yet.
  bool _fadeOutAsked = false;

  /// The user's own-volume setting; only counts where [_systemVolume].
  bool _ownVolume = false;

  /// General speed and the exceptions restored alongside the queue.
  double _speed = PlaybackSpeed.normal;
  final SongSpeedStore _songSpeeds;
  final _ownSpeeds = <TrackId, double>{};
  final _pendingSpeeds = <TrackId, double?>{};
  Future<void>? _writingSpeeds;
  TrackId? _handedTrack;

  /// What is loaded, with the latest value for a late listener.
  Stream<NowPlaying> get nowPlaying => _now.stream;

  /// Why each song that failed could not play; a new map on every change.
  Stream<Map<TrackId, PlayFailure>> get failures => _failures.stream;

  /// Looks again for the files that did not open. A song whose file is back
  /// loses its reason and may be picked by itself again; nothing starts to
  /// play.
  Future<void> recheckFiles() => _recheckFiles();

  /// The current entry once the engine has loaded it and play intent is active,
  /// or null while idle, paused, or still opening.
  Stream<({int entryId, TrackId trackId, int loadId})?> get openedPlaying =>
      _openedPlaying.stream;
  Stream<QueueView> get queueView => _view.stream;
  Stream<PlaybackPosition> get position => _pos.stream;

  /// Whether the user waits for sound, and for how long (see
  /// [PlaybackLoading]).
  Stream<PlaybackLoading> get loading => _loading.stream;

  /// The loading state now, for a reader that must not wait for a stream
  /// event (a notice about a load that may be over by the time it shows).
  PlaybackLoading get loadingNow => _loading.value;
  Stream<PlaybackNotice> get notices => _noticeCtrl.stream;

  /// The old queue each time a non-empty queue was cleared or replaced by
  /// `playTracks`, after the change is stored. For saved-queue history.
  Stream<ReplacedQueue> get queueReplaced => _replacedCtrl.stream;

  ReplacedQueue _replacedNow(List<TrackId>? next) => ReplacedQueue(
    tracks: [for (final i in _queue.items) i.trackId],
    userOrder: [
      for (final i in [..._queue.items]..sort(compareBySortKey)) i.trackId,
    ],
    context: _context,
    next: next,
  );

  /// Each entry the engine finished by itself, after the state it left
  /// behind was published. Never for failures, skips, jumps or seeks.
  Stream<TrackEnd> get trackEnds => _trackEndsCtrl.stream;

  /// Installs (or, with null, removes) the stop policy. The controller drops
  /// it when it consumes a stop and on [clearQueue]; the owner of the policy
  /// decides otherwise. Does nothing after [dispose].
  Future<void> setSleepStopPolicy(SleepStopPolicy? policy) {
    if (_disposed) return Future.value();
    return _cmd(() async {
      _policy = policy;
      _withheldFor = null;
    }, keepsSleepFade: true);
  }

  /// The policy's answer may have changed: decide the next entry again.
  /// Does nothing after [dispose].
  /// A hand-over withheld for the old answer is forgotten: the freshest
  /// answer decides.
  Future<void> sleepPolicyChanged() => _disposed
      ? Future.value()
      : _cmd(() async {
          _withheldFor = null;
        }, keepsSleepFade: true);

  /// Play, pause or stop, and the volume.
  Stream<TransportView> get transport => _transport.stream;

  /// The position after each explicit seek (a seek command, or Previous at
  /// the first entry), and when a pause fade-out ends (so the media session
  /// gets the position it paused at); not the ticks of normal playback.
  Stream<Duration> get seeks => _seekCtrl.stream;
  QueueState get queueState => _queue;
  PlayIntent get intent => _intent;
  PlayContext? get context => _context;

  /// Fades the volume to silence over [length] for the sleep timer, leaving
  /// the play state alone. Ignored while not playing. A command other than
  /// the sleep and speed ones ends the fade. Never throws; does nothing after [dispose].
  Future<void> fadeOutForSleep(Duration length) =>
      _sleepCmd(() => _startFade(length));

  /// Ends the fade and gives the user's volume back at once; playback goes
  /// on. Nothing happens without a fade. Never throws.
  Future<void> endSleepFade() => _sleepCmd(_endFadeNow);

  /// [pause] for the sleep timer: the fade ends, and the user's volume goes
  /// back only after the engine paused. Never throws.
  Future<void> sleepPause() => _sleepCmd(
    () => _pauseBody(immediate: true),
    keepsFade: false,
    reconcile: true,
  );

  /// Pauses at once for a volume that reached 0, with no fade-out. With
  /// [hold] the pause waits for the sound to come back ([resumeFromSilence]).
  /// Nothing unless playing. Does nothing after [dispose].
  Future<void> pauseForSilence({required bool hold}) => _disposed
      ? Future.value()
      : _cmd(() => _pauseForSilenceBody(hold: hold), keepsSleepFade: true);

  /// Plays again after a [pauseForSilence] with a hold: only the same entry,
  /// paused, within [limit] (null = no limit) of the pause. Over the limit the
  /// hold is dropped. Does nothing after [dispose].
  Future<void> resumeFromSilence(Duration? limit) => _disposed
      ? Future.value()
      : _cmd(() => _resumeFromSilenceBody(limit), keepsSleepFade: true);

  /// Forgets the hold; the song stays paused. A sleep fade goes on. Does
  /// nothing after [dispose].
  Future<void> dropSilenceHold() => _disposed
      ? Future.value()
      : _cmd(
          () async => _silenceHold = null,
          reconcile: false,
          keepsSleepFade: true,
        );

  /// Milliseconds on the controller's clock, for the sleep timer.
  int get nowMs => _clock();

  /// Runs [body] as a task of the chain. Every command ends a running sleep
  /// fade, except the sleep and speed commands that pass [keepsSleepFade].
  Future<T> _cmd<T>(
    Future<T> Function() body, {
    bool reconcile = true,
    bool keepsSleepFade = false,
  }) => _chain.run(
    () => _task(body, reconcile: reconcile, keepsSleepFade: keepsSleepFade),
  );

  void _throwIfAbandoned() {
    if (_abandoned) throw StateError('the serial chain is closed');
  }

  /// The body of one chain task: see [_cmd].
  Future<T> _task<T>(
    Future<T> Function() body, {
    bool reconcile = true,
    bool keepsSleepFade = false,
  }) async {
    _throwIfAbandoned();
    if (!keepsSleepFade) _endFadeDeferred();
    if (reconcile) _dirty = true;
    try {
      final result = await body();
      _throwIfAbandoned();
      if (!reconcile) await _restoreVolumeUnlessDirty();
      return result;
    } finally {
      _publish();
    }
  }

  /// A command that replaces the queue with [tracks]: the start guard looks
  /// first. A refusal changes nothing (no queue, position, intent, undo,
  /// sleep fade or publish), says why with one notice and returns
  /// [onRefused]; the command keeps its place in the chain. An accepted play
  /// is an ordinary command.
  Future<T> _startCmd<T>(
    List<TrackId> tracks,
    int startIndex,
    Future<T> Function() body, {
    required T Function() onRefused,
  }) => _chain.run(() async {
    _throwIfAbandoned();
    if (await _refused(tracks, startIndex)) return onRefused();
    return _task(body);
  });

  /// Runs the start guard on [tracks] at [startIndex]. Returns true when
  /// refused (after emitting one [TrackSkipped] notice) or when the controller
  /// was disposed while the guard waited.
  Future<bool> _refused(List<TrackId> tracks, int startIndex) async {
    final refusal = await _refusalOf(tracks, startIndex);
    // Closed while the guard waited: replace nothing, say nothing.
    if (_disposed) return true;
    if (refusal == null) return false;
    String title;
    try {
      title = await _titles.titleOf(refusal.first);
    } on Object catch (e) {
      _log.warning('title of a refused play failed: ${e.runtimeType}');
      title = '';
    }
    if (_disposed) return true;
    _notice(TrackSkipped(title, refusal.reason, refusal.count));
    return true;
  }

  /// The guard's answer; a failing guard lets the play through (the player
  /// still skips what cannot play), logged by type only.
  Future<StartRefusal?> _refusalOf(List<TrackId> tracks, int startIndex) async {
    final guard = _startGuard;
    if (guard == null) return null;
    try {
      return await guard(tracks, startIndex);
    } on Object catch (e) {
      _log.warning('start guard failed: ${e.runtimeType}');
      return null;
    }
  }

  /// Completes when the queued commands and the reconcile after them are done.
  Future<void> settled() => _chain.whenIdle();

  /// Writes the session (position, current entry, context), pending song
  /// speeds and the open listen for the exit and background flushes. Uses
  /// the saver's last snapshot and each writer's own queue, so a command
  /// stuck on the engine cannot hold it up. Does not flush the settings
  /// store itself.
  Future<void> flushPlayback({bool listens = true}) async {
    if (_abandoned) return;
    final saved = _saver.snapshot();
    if (saved != null) {
      for (final (key, write) in <(String, Future<void> Function())>[
        (
          positionMsSetting.key,
          () => writeSetting(
            _settings,
            positionMsSetting,
            saved.position.inMilliseconds,
          ),
        ),
        (
          currentEntrySetting.key,
          () => writeSetting(_settings, currentEntrySetting, saved.entryId),
        ),
        (
          contextSetting.key,
          () => writeSetting(_settings, contextSetting, saved.context),
        ),
      ]) {
        if (_abandoned) return;
        try {
          await write();
        } on Object catch (e) {
          _log.warning('could not save $key on flush: ${e.runtimeType}');
        }
      }
    }
    if (_abandoned) return;
    if (listens) await _listens.flush();
    if (_abandoned) return;
    await _writingSpeeds;
  }

  /// Writes the open listen and waits for the recorder's own queue.
  Future<void> flushListens() => _listens.flush();

  int _nowMs() => _clock();

  void _notice(PlaybackNotice n) {
    if (_abandoned || _noticeCtrl.isClosed) return;
    _noticeCtrl.add(n);
  }

  void _publish() {
    if (_abandoned) return;
    _updateLoading();
    _checkSilenceHold();
    // Keep repeat-count ownership in sync (also drops the count on stop/end).
    if (_syncRepeatOwner()) _dirty = true;
    final cur = _queue.currentItem;
    _dropNetworkMarks(cur?.trackId);
    if (cur?.entryId != _publishedEntry ||
        _stoppedOrEnded != _publishedStopped) {
      _publishedEntry = cur?.entryId;
      _publishedStopped = _stoppedOrEnded;
      _repeatRevision++;
    }
    _now.add(
      NowPlaying(
        entryId: cur?.entryId,
        trackId: cur?.trackId,
        playing: cur != null && _intent == PlayIntent.playing,
        index: _queue.current,
        length: _queue.length,
        context: cur == null ? null : _context,
      ),
    );
    final loaded = _loaded;
    final opened =
        cur != null &&
            _intent == PlayIntent.playing &&
            !_atEnd &&
            !_forceReload &&
            _loadedOk &&
            loaded != null &&
            loaded.entryId == cur.entryId
        ? (entryId: cur.entryId, trackId: cur.trackId, loadId: loaded.handoff)
        : null;
    _openedPlaying.add(opened);
    _view.add(
      QueueView(
        items: _queue.items,
        current: _queue.current,
        shuffled: _queue.shuffled,
        repeat: _queue.repeat,
        repeatTimes: _repeatTimes,
        stopped: _stoppedOrEnded,
      ),
    );
    _pos.add(_positionView());
    _transport.add(
      TransportView(
        intent: _intent,
        volume: _volume,
        speed: _activeSpeed,
        generalSpeed: _speed,
        ownSpeed: _ownSpeeds.containsKey(cur?.trackId),
        silenceHeld: _silenceHold != null,
      ),
    );
    _saver.observe(
      entryId: cur?.entryId,
      context: _context,
      position: _position,
      playing: _intent == PlayIntent.playing && _enginePlaying,
    );
    _observeListen();
    _persistCurrent();
    _persistRun();
  }

  void _persistCurrent() {
    if (restoring) return;
    final id = _queue.currentItem?.entryId;
    if (id == _savedCurrent) return;
    _savedCurrent = id;
    _writeSetting(currentEntrySetting, id);
  }

  /// The play-next run, written when it changes, so a "play next" after a
  /// restart still goes behind it.
  void _persistRun() {
    if (restoring) return;
    final ids = _queue.playNextRunIds.toList();
    if (listEquals(ids, _savedRun)) return;
    _savedRun = ids;
    _writeSetting(playNextRunSetting, ids);
  }

  void _writeSetting<T>(Setting<T> setting, T value) {
    if (_abandoned) return;
    writeSetting(_settings, setting, value).catchError((Object e) {
      _log.warning('could not save ${setting.key}: ${e.runtimeType}');
    });
  }

  /// Writes [edit] to the database; memory changes only when that worked.
  Future<QueueEdit> _applyEdit(QueueEdit edit) async {
    final applied = await _repo.apply(edit, _nowMs());
    if (_abandoned) return applied;
    _queue = applied.next;
    return applied;
  }

  // ---- PlaybackCommands ----

  @override
  Future<bool> playTracks(
    List<TrackId> tracks, {
    int? startIndex,
    bool shuffle = false,
    required PlayContext context,
  }) {
    if (tracks.isEmpty) {
      return Future.error(ArgumentError.value(tracks, 'tracks', 'is empty'));
    }
    final first = startIndex ?? 0;
    if (first < 0 || first >= tracks.length) {
      return Future.error(RangeError.index(first, tracks, 'startIndex'));
    }
    return _startCmd(tracks, first, () async {
      await _replaceQueue(tracks, startIndex, shuffle, context);
      return true;
    }, onRefused: () => false);
  }

  Future<void> _replaceQueue(
    List<TrackId> tracks,
    int? startIndex,
    bool shuffle,
    PlayContext context, {
    bool asked = true,
  }) async {
    final first = startIndex ?? 0;
    // Opening a queue keeps the user's shuffle mode: with shuffle already on
    // the new queue is shuffled too, and `shuffle: true` turns it on.
    final shuffled = shuffle || _queue.shuffled;
    List<int>? order;
    if (shuffled) {
      final rest = [
        for (var i = 0; i < tracks.length; i++)
          if (i != first) i,
      ]..shuffle(_random);
      order = [first, ...rest];
    }
    // Captured before the queue is reassigned, so the event carries the old one.
    final replaced = _queue.items.isEmpty ? null : _replacedNow(tracks);
    final items = await _repo.replace(tracks, _nowMs(), shuffleOrder: order);
    if (_abandoned) return;
    _queue = QueueState(
      items: items,
      current: shuffled ? 0 : first,
      shuffled: shuffled,
      repeat: _queue.repeat,
    );
    _context = context;
    _intent = PlayIntent.playing;
    _undo = null;
    _repeatRevision++;
    _resetPlayback(replaced: replaced != null);
    // A shuffled start and Play all (no startIndex) are the app's pick, not the
    // user's. A list of one song is that song, however it was asked for.
    if (asked && !shuffle && (startIndex != null || tracks.length == 1)) {
      _askedEntry = _queue.currentItem?.entryId;
    }
    _thaw();
    _writeSetting(shuffleSetting, shuffled);
    _writeSetting(contextSetting, context);
    _saver.writeNow(Duration.zero);
    if (replaced != null && !_replacedCtrl.isClosed) {
      _replacedCtrl.add(replaced);
    }
  }

  /// The next load starts at 0 and ticks of the old file are ignored until
  /// the new one reports it opened.
  void _rewind() {
    _position = Duration.zero;
    _startAt = Duration.zero;
    _furthest = Duration.zero;
    _loadedOk = false;
    _heldDurationMs = null;
    _stopLoadOf = null;
    _listenAs = null;
    // A jump or retry starts a new wait: no grace from earlier sound.
    _ldSoundedFor = null;
    _resetProgress();
  }

  /// A new current entry: forget position, failures and skipped marks.
  void _resetPlayback({bool replaced = false}) {
    _disarmPlayFade();
    _rewind();
    _duration = null;
    _endFailRun();
    _failedStop = false;
    _bad.clear();
    _askedEntry = null;
    _atEnd = false;
    _forceReload = true;
    _pairedFailureToken = null;
    _liftUserBlocks();
    _syncRepeatOwner(forceChange: replaced);
  }

  @override
  Future<void> playNext(List<TrackId> tracks) {
    if (tracks.isEmpty) return Future.value();
    return _chain.run(() async {
      _throwIfAbandoned();
      if (_queue.items.isEmpty && await _refused(tracks, 0)) return;
      return _task(() async {
        if (_queue.items.isEmpty) {
          return _replaceQueue(
            tracks,
            null,
            false,
            const PlayContext(PlayContextKind.queue),
          );
        }
        await _applyEdit(insertPlayNext(_queue, tracks, _keys));
      });
    });
  }

  @override
  Future<void> enqueue(List<TrackId> tracks) {
    if (tracks.isEmpty) return Future.value();
    return _chain.run(() async {
      _throwIfAbandoned();
      if (_queue.items.isEmpty && await _refused(tracks, 0)) return;
      return _task(() async {
        if (_queue.items.isEmpty) {
          return _replaceQueue(
            tracks,
            null,
            false,
            const PlayContext(PlayContextKind.queue),
          );
        }
        await _applyEdit(q.enqueue(_queue, tracks, _keys));
      });
    });
  }

  // Identity, not `==`: playing the same list again makes an equal context
  // for another queue. A sleep fade goes on, as the user pressed nothing.
  @override
  Future<bool> appendTo(PlayContext owner, List<TrackId> tracks) =>
      _cmd(() async {
        if (tracks.isEmpty ||
            _queue.items.isEmpty ||
            !identical(_context, owner)) {
          return false;
        }
        await _applyEdit(q.enqueue(_queue, tracks, _keys));
        return true;
      }, keepsSleepFade: true);

  // ---- transport ----

  Future<void> play() => _cmd(() async {
    if (_queue.items.isEmpty) {
      _notice(const QueueEmpty());
      return;
    }
    _startPlaying();
  });

  /// Play intent on. After the queue ran out, play goes to what was added
  /// behind the finished entry; with nothing there it starts over from the
  /// first entry in play order.
  ///
  /// [asked] false: nobody pressed anything (sound came back), so the entry
  /// does not become an asked one.
  void _startPlaying({bool asked = true}) {
    // Read first: the jump below turns a stopped intent into playing.
    final starting = _intent != PlayIntent.playing;
    // A queue that ran out moves on: nobody chose the song it moves to.
    if (asked && !_loadedOk && !_atEnd) {
      _askedEntry = _queue.currentItem?.entryId;
    }
    if (_atEnd) {
      _jump(nextIndex(_queue, auto: false) ?? 0);
    } else {
      _thaw();
      _endFailRun();
      _bad.clear();
    }
    _failedStop = false;
    // A user play (Retry included) starts the count of cuts over.
    _cutsInRow = null;
    _stopLoadOf = null;
    _liftUserBlocks();
    _silenceHold = null;
    _intent = PlayIntent.playing;
    // Only a user's Play fades in; the jump above (a queue that ran out)
    // already started another entry.
    if (starting) _armPlayFade();
  }

  /// Pause. [immediate] skips the fade-out (headphones unplugged, a call,
  /// the app closing): the engine is paused at once, and a fade already
  /// running is cut short, also when the intent is already paused.
  Future<void> pause({bool immediate = false}) {
    // On the press: music must not start by itself after it.
    overrulePendingPlays();
    return _cmd(() => _pauseBody(immediate: immediate));
  }

  Future<void> _pauseBody({bool immediate = false}) async {
    _silenceHold = null;
    if (_intent == PlayIntent.playing) {
      _noteLoadToStop();
      _intent = PlayIntent.paused;
      _saveNow();
      _fadeOutAsked =
          !immediate && readSetting(_settings, fadeOutMsSetting) > 0;
    }
    // A fade-in that was asked in this burst but never started is dropped.
    _disarmPlayFade();
    if (immediate) _endPlayFadeDeferred();
  }

  Future<void> playPause() {
    // On the press, as [pause] does; in its turn only when a command still
    // waiting made it a pause.
    final pausing = _intent == PlayIntent.playing;
    if (pausing) overrulePendingPlays();
    return _cmd(() async {
      if (_intent == PlayIntent.playing) {
        if (!pausing) overrulePendingPlays();
        await _pauseBody();
      } else if (_queue.items.isEmpty) {
        _notice(const QueueEmpty());
      } else {
        _startPlaying();
      }
    });
  }

  /// A real state: the entry stays current, the engine is emptied and the
  /// position goes back to 0 (also the saved one), so Play starts the entry
  /// from the beginning.
  Future<void> stop() {
    // On the press, not when its turn in the command queue comes.
    overrulePendingPlays();
    return _cmd(() async {
      _thaw();
      _disarmPlayFade();
      _intent = PlayIntent.stopped;
      _failedStop = false;
      _rewind();
      _forceReload = true;
      _pairedFailureToken = null;
      _saveNow();
    });
  }

  Future<void> next() => _cmd(() async {
    if (_queue.items.isEmpty) return;
    final i = await _stepIndex(auto: false);
    if (_abandoned) return;
    if (i == null) {
      _notice(const QueueEnd());
      return;
    }
    _jump(i);
  });

  /// Always the previous entry; at the first one, back to the start.
  Future<void> previous() => _cmd(() async {
    if (_queue.items.isEmpty) return;
    await _previousBody();
  });

  Future<void> _previousBody() async {
    final i = previousIndex(_queue);
    if (i == null) {
      _notice(const FirstTrack());
      await _seekTo(Duration.zero);
      return;
    }
    _jump(i);
    _askedEntry = _queue.currentItem?.entryId;
  }

  /// "Previous" from a button or the system media controls. With the
  /// restart policy on and the track past [_previousRestartAfter] it restarts
  /// the track; otherwise it is [previous]. The policy is read when the
  /// command runs, with the same position the seek bar shows. Swipes call
  /// [previous] directly: they animate to the previous card.
  Future<void> previousPressed() => _cmd(() async {
    if (_queue.items.isEmpty) return;
    final restart =
        readSetting(_settings, previousButtonSetting) ==
        PreviousButtonPolicy.restartAfter3s;
    if (restart && _position > _previousRestartAfter) {
      await _seekTo(Duration.zero);
      return;
    }
    await _previousBody();
  });

  /// Plays [id] now without replacing the queue. [replacing] still queued:
  /// [id] takes that entry's place. Else it goes right after the current
  /// entry, ahead of the "play next" ones.
  Future<void> playNow(TrackId id, {int? replacing}) {
    // On the press, as [playEntry].
    overrulePendingPlays();
    return _chain.run(() async {
      _throwIfAbandoned();
      if (await _refused([id], 0)) return;
      return _task(() async {
        if (_queue.items.isEmpty) {
          return _replaceQueue(
            [id],
            0,
            false,
            const PlayContext(PlayContextKind.queue),
          );
        }
        final swaps = replacing != null && _queue.indexOfEntry(replacing) >= 0;
        final edit = swaps
            ? replaceEntry(_queue, replacing, id)
            : insertNow(_queue, id, _keys);
        final at = swaps ? _queue.indexOfEntry(replacing) : edit.next.current!;
        await _applyEdit(edit);
        if (_abandoned) return;
        _jump(at);
        _askedEntry = _queue.currentItem?.entryId;
        _intent = PlayIntent.playing;
      });
    });
  }

  Future<void> playEntry(int entryId) {
    // On the press, not when its turn in the command queue comes.
    overrulePendingPlays();
    return _cmd(() async {
      final i = _queue.indexOfEntry(entryId);
      if (i < 0) return;
      _jump(i);
      _askedEntry = entryId;
      _intent = PlayIntent.playing;
    });
  }

  /// Makes the entry at play-order [index] current (a user action). With
  /// [loop], a counted repeat consumes one play instead of dropping the count.
  /// With [notifyRepeatDrop] false (failure, skip, or sleep stop), a dropped
  /// count stays silent so any failure or skip notice stays on screen.
  void _jump(
    int index, {
    bool user = true,
    bool loop = false,
    bool sleep = false,
    bool notifyRepeatDrop = true,
  }) {
    if (loop && _repeatTimes > 0) {
      _repeatTimes--;
      _writeSetting(repeatCountSetting, _repeatTimes);
    } else if (sleep) {
      _dropRepeatTimes();
    }
    _pairedFailureToken = null;
    _silenceHold = null;
    // A user command that asks for the entry sets it again afterwards.
    if (user || _queue.items[index].entryId != _queue.currentItem?.entryId) {
      _askedEntry = null;
    }
    _queue = _queue.withCurrent(index, _queue.playNextRunIds);
    // Another entry never fades in.
    _disarmPlayFade();
    _rewind();
    _duration = null;
    _atEnd = false;
    _forceReload = true;
    final wasFailedStop = _failedStop;
    _failedStop = false;
    if (user) _thaw();
    _saveNow();
    if (user) {
      _endFailRun();
      _cutsInRow = null;
      _bad.clear();
      _liftUserBlocks();
      if (_intent == PlayIntent.stopped || wasFailedStop) {
        _intent = PlayIntent.playing;
      }
    }
    _syncRepeatOwner(notify: notifyRepeatDrop && !sleep);
  }

  /// Does nothing while the file of the current entry is not open (the
  /// loading state says `opening`); the future still completes.
  Future<void> seek(Duration position) => _cmd(
    () => _loading.value.isOpening ? Future.value() : _seekTo(position),
    reconcile: false,
  );

  Future<void> seekRelative(Duration delta) => _cmd(
    () =>
        _loading.value.isOpening ? Future.value() : _seekTo(_position + delta),
    reconcile: false,
  );

  Future<void> _seekTo(Duration target) async {
    final current = _queue.currentItem;
    if (current == null) return;
    // A seek is a choice of this song too: an outage does not move off it.
    _askedEntry = current.entryId;
    await _settlePlayFade();
    if (_abandoned) return;
    var p = target < Duration.zero ? Duration.zero : target;
    final d = _duration;
    if (d != null && p > d) p = d;
    final from = _position;
    _position = p;
    _startAt = p;
    _furthest = p;
    _resetProgress();
    _atEnd = false;
    if (_loaded != null) {
      _thaw();
      _seekTarget = p;
      _seekFrom = from;
      _seekArrived = false;
      _seekSerial++;
      final remote = _remoteUri.containsKey(_loaded);
      _unheardSeek = remote ? p : null;
      _unheardFile = remote ? _loaded : null;
      _seekFile = _loaded;
      _seekDeadlineMs = _nowMs() + _seekGuard.inMilliseconds;
      await _engine?.seek(p);
    }
    // The target, not whatever tick came in while the seek was in flight.
    _saver.save(p);
    if (!_seekCtrl.isClosed) _seekCtrl.add(p);
  }

  /// Sets the volume (0-100). Reaching 0 remembers the level it left, a
  /// later non-zero volume forgets it (see [toggleMute]).
  Future<void> setVolume(int volume) =>
      _cmd(() => _applyVolume(volume.clamp(0, 100)), reconcile: false);

  /// Mutes (volume 0), or returns to the level before the mute (100 when
  /// none is known).
  Future<void> toggleMute() => _cmd(
    () => _applyVolume(_volume == 0 ? (_volumeBeforeMute ?? 100) : 0),
    reconcile: false,
  );

  /// Volume steps from a scroll wheel. A muted player continues from the
  /// level before the mute, which also unmutes it.
  Future<void> changeVolumeBy(int delta) => _cmd(() {
    final base = _volume == 0 ? (_volumeBeforeMute ?? 0) : _volume;
    return _applyVolume((base + delta).clamp(0, 100));
  }, reconcile: false);

  Future<void> _applyVolume(int volume) async {
    if (volume == 0 && _volume > 0) {
      _volumeBeforeMute = _volume;
      _writeSetting(volumeBeforeMuteSetting, _volumeBeforeMute);
    } else if (volume > 0 && _volumeBeforeMute != null) {
      _volumeBeforeMute = null;
      _writeSetting(volumeBeforeMuteSetting, null);
    }
    _volume = volume;
    _writeSetting(volumeSetting, volume);
    await _sendVolume();
  }

  /// Sends the level to the engine, or leaves it to the restore that waits
  /// for a pause.
  Future<void> _sendVolume() async {
    if (_restoreVolumePending) {
      await _restoreVolumeUnlessDirty();
    } else {
      await _engine?.setVolume(_outVolume).catchError(_volumeFailed);
    }
  }

  void _volumeFailed(Object error, StackTrace stack) {
    _log.warning('set volume failed: ${error.runtimeType}', null, stack);
    if (_disposed) return;
    _restoreVolumePending = true;
    _dirty = true;
  }

  /// Switches between the system level and the app's own level (only where
  /// the platform has a system volume). The own level is never lost by the
  /// switch: it stays in [volumeSetting].
  Future<void> setOwnVolume(bool on) => _cmd(() async {
    _ownVolume = on;
    _writeSetting(ownVolumeSetting, on);
    await _sendVolume();
  }, reconcile: false);

  /// Sets the active speed (0.5..2, snapped to 0.05, non-finite becomes 1).
  /// When [forEntry] is given it must still be current when the command runs.
  /// Leaves a running sleep fade alone.
  Future<void> setSpeed(double speed, {int? forEntry}) => _cmd(
    () => _applySpeed(PlaybackSpeed.snap(speed), forEntry: forEntry),
    reconcile: false,
    keepsSleepFade: true,
  );

  /// Moves the speed by [steps] of 0.05. The step is counted from the speed
  /// the command finds when it runs, so quick key repeats lose none.
  Future<void> changeSpeedBy(int steps) => _cmd(
    () => _applySpeed(PlaybackSpeed.stepped(_activeSpeed, steps)),
    reconcile: false,
    keepsSleepFade: true,
  );

  /// Keeps the speed currently heard for [track], or returns it to the
  /// general speed. A late switch for a different song has no effect.
  /// When turning on, [restoreGeneral] rolls back edits since opening the controls.
  Future<void> setSongSpeed(
    TrackId track, {
    required bool on,
    double? restoreGeneral,
  }) => _cmd(
    () => _toggleSongSpeed(track, on, restoreGeneral),
    reconcile: false,
    keepsSleepFade: true,
  );

  /// Sets the base repeat mode. Also ends a counted repeat, even when the mode
  /// is the one already set.
  Future<void> setRepeat(RepeatMode mode) => _cmd(() async {
    if (_queue.repeat == mode && _repeatTimes == 0) return;
    _queue = _queue.copyWith(repeat: mode);
    _writeSetting(repeatSetting, mode);
    _repeatRevision++;
    _dropRepeatTimes();
  });

  /// One step of the repeat button: off → all → one → off. From a counted
  /// repeat or "all, reshuffled" it goes to off. The next mode is read inside
  /// the command, so quick presses make one step each. Raises a
  /// [RepeatCycled] notice, with an undo when a counted repeat or a reshuffled
  /// repeat was left. Does nothing on an empty queue.
  Future<void> cycleRepeat() => _cmd(() async {
    if (_queue.items.isEmpty) return;
    final from = _queue.repeat;
    final times = _repeatTimes;
    final leaves = times > 0 || from == RepeatMode.allShuffled;
    final to = leaves
        ? RepeatMode.off
        : switch (from) {
            RepeatMode.off => RepeatMode.all,
            RepeatMode.all => RepeatMode.one,
            RepeatMode.one || RepeatMode.allShuffled => RepeatMode.off,
          };
    if (_queue.repeat != to) {
      _queue = _queue.copyWith(repeat: to);
      _writeSetting(repeatSetting, to);
    }
    _repeatRevision++;
    _dropRepeatTimes();
    final revision = _repeatRevision;
    _notice(
      RepeatCycled(
        to,
        undo: leaves ? () => _restoreRepeat(from, times, revision) : null,
      ),
    );
  });

  /// Puts back the mode and the remaining count that [cycleRepeat] left, when
  /// nothing changed them since: no change of the mode or count, no change of
  /// the current entry or stop in between, even one that came back. A disposed
  /// player has nothing to restore.
  Future<void> _restoreRepeat(RepeatMode mode, int times, int revision) {
    if (_disposed) return Future.value();
    return _cmd(() async {
      if (_repeatRevision != revision) return;
      if (_queue.repeat != mode) {
        _queue = _queue.copyWith(repeat: mode);
        _writeSetting(repeatSetting, mode);
      }
      if (times > 0) {
        _repeatTimes = times;
        _repeatEntry = _queue.currentItem?.entryId;
        _writeSetting(repeatCountSetting, times);
      }
      _repeatRevision++;
    });
  }

  /// Plays the current entry [times] more times, then goes on in the repeat
  /// mode set now (1 to [maxRepeatTimes]; 0 ends the count). Under repeat one
  /// the base becomes off: looping forever would make the count meaningless.
  /// Does nothing without a queue, or while stopped or after the queue ran out.
  Future<void> setRepeatTimes(int times) =>
      _cmd(() async => _setRepeatTimesBody(times));

  void _setRepeatTimesBody(int times) {
    if (_stoppedOrEnded) return;
    final count = times.clamp(0, maxRepeatTimes);
    if (count == _repeatTimes) return;
    if (count == 0) {
      _dropRepeatTimes();
      return;
    }
    if (_queue.repeat == RepeatMode.one) {
      _queue = _queue.copyWith(repeat: RepeatMode.off);
      _writeSetting(repeatSetting, RepeatMode.off);
    }
    _repeatTimes = count;
    _repeatEntry = _queue.currentItem?.entryId;
    _repeatRevision++;
    _writeSetting(repeatCountSetting, count);
  }

  /// Playback is stopped, or the queue is empty or ran out and waits for Play.
  bool get _stoppedOrEnded =>
      _queue.items.isEmpty || _intent == PlayIntent.stopped || _atEnd;

  /// Enforces repeat-count ownership on entry change or stop/end.
  ///
  /// Drops the count whenever playback stops/ends or the current entry changes
  /// from the entry the count belonged to. Emits [RepeatCountDropped] only
  /// when [notify] is true and a different active entry took over (user
  /// navigation, queue replace/removal, undo, or an automatic hand-over race),
  /// staying silent on failure, unplayable-skip, cut-short, and sleep-stop
  /// paths so their notices stay on screen.
  ///
  /// Returns true when a non-zero count was dropped.
  bool _syncRepeatOwner({bool notify = true, bool forceChange = false}) {
    if (_stoppedOrEnded) {
      _repeatEntry = null;
      return _dropRepeatTimes();
    }
    final cur = _queue.currentItem?.entryId;
    if (!forceChange && cur == _repeatEntry) return false;
    final hadEntry = _repeatEntry != null;
    _repeatEntry = cur;
    if (!hadEntry || cur == null || _repeatTimes == 0) return false;
    return _dropRepeatTimes(notify: notify);
  }

  /// Ends a counted repeat. Returns true when a count was active and dropped.
  /// With [notify], emits [RepeatCountDropped] so the user can apply the same
  /// count to the now-current entry.
  bool _dropRepeatTimes({bool notify = false}) {
    final dropped = _repeatTimes;
    if (dropped == 0) return false;
    _repeatTimes = 0;
    _repeatRevision++;
    _writeSetting(repeatCountSetting, 0);
    if (notify) _notifyRepeatDropped(dropped);
    return true;
  }

  void _notifyRepeatDropped(int count) {
    final entryId = _queue.currentItem?.entryId;
    if (entryId == null || _stoppedOrEnded) return;
    _notice(
      RepeatCountDropped(count, apply: () => _applyRepeatCount(count, entryId)),
    );
  }

  /// Sets a dropped repeat [count] on [entryId] while that entry is still
  /// current and playback is active. A disposed player has nothing to update.
  Future<void> _applyRepeatCount(int count, int entryId) {
    if (_disposed) return Future.value();
    return _cmd(() async {
      if (_queue.currentItem?.entryId != entryId || count <= 0) return;
      _setRepeatTimesBody(count);
    });
  }

  /// The last entry of a pass under "repeat all, reshuffled", with no extra
  /// plays of it left (for an automatic advance): going on starts a new pass.
  bool _endsPass({required bool auto}) =>
      _queue.repeat == RepeatMode.allShuffled &&
      _queue.current != null &&
      _queue.current == _queue.length - 1 &&
      (!auto || _repeatTimes == 0);

  /// Starts a new pass: a fresh random order of the whole queue, shuffle on,
  /// the first entry current.
  Future<void> _newPass() async {
    await _applyEdit(reshufflePass(_queue, _random, _keys));
    _writeSetting(shuffleSetting, true);
  }

  /// The index to go on to. At the end of a reshuffled pass the new pass is
  /// made first and its first entry is returned.
  Future<int?> _stepIndex({required bool auto}) async {
    if (_endsPass(auto: auto)) {
      await _newPass();
      return 0;
    }
    return nextIndex(_queue, auto: auto, loops: _repeatTimes);
  }

  /// Shuffle on shuffles the entries after the current one; off restores the
  /// order the user built.
  Future<void> setShuffle(bool on) => _cmd(() async {
    if (on == _queue.shuffled) return;
    await _applyEdit(
      on ? shuffleUpcoming(_queue, _random, _keys) : unshuffle(_queue),
    );
    _writeSetting(shuffleSetting, on);
  });

  /// Shuffles the upcoming entries again (shuffle turns on if it was off).
  Future<void> reshuffleUpcoming() => _cmd(() async {
    await _applyEdit(shuffleUpcoming(_queue, _random, _keys));
    _writeSetting(shuffleSetting, true);
  });

  // ---- queue edits ----

  /// Removes [entryIds] now (current-entry handling included); null when
  /// nothing matched. Shared by [remove] and [removeEntriesForTool].
  Future<QueueEdit?> _removeNow(Set<int> entryIds) async {
    final currentId = _queue.currentItem?.entryId;
    final edit = q.remove(
      _queue,
      entryIds,
      positionMs: _position.inMilliseconds,
      playing: _intent == PlayIntent.playing,
    );
    if (edit.isNoop) return null;
    await _applyEdit(edit);
    if (_abandoned) return null;
    if (_pairedFailureToken != null &&
        entryIds.contains(_pairedFailureToken!.entryId)) {
      _pairedFailureToken = null;
    }
    if (currentId != null && entryIds.contains(currentId)) {
      _thaw();
      if (_queue.current == null) _intent = PlayIntent.stopped;
      _resetPlayback();
      _saver.writeNow(Duration.zero);
    }
    return edit;
  }

  /// Removes entries; the result undoes it until a newer removal or a new
  /// queue. Null when nothing matched.
  Future<UndoToken?> remove(Set<int> entryIds) => _cmd(() async {
    final edit = await _removeNow(entryIds);
    return edit == null ? null : _remember(edit.undo);
  });

  /// [remove] for an AI tool: returns the entries that were really removed
  /// (ids not in the queue are ignored). It does not touch the user's pending
  /// undo token, which stays valid, and returns no token of its own.
  Future<List<RemovedQueueEntry>> removeEntriesForTool(Set<int> entryIds) =>
      _cmd(() async {
        final present = [
          for (final i in _queue.items)
            if (entryIds.contains(i.entryId))
              RemovedQueueEntry(entryId: i.entryId, trackId: i.trackId),
        ];
        if (present.isEmpty) return const <RemovedQueueEntry>[];
        await _removeNow({for (final e in present) e.entryId});
        return present;
      });

  /// Replaces the queue with [visible] for an AI tool and starts playing at
  /// [startIndex], with the queue context labelled
  /// [contextLabel] (the caller passes its localized text). Keeps the current
  /// shuffle mode, as for any new queue.
  ///
  /// Returns what the tool needs to offer a restore:
  /// - `previous`: the queue it replaced, null when the queue was empty.
  ///   `previous.tracks` is in play order (shuffled order when `shuffled`),
  ///   `previous.userOrder` the order the user built.
  /// - `previousIndex`: the current position in play order, null when nothing
  ///   was loaded.
  /// - `shuffled`: whether shuffle was on. To restore, play `userOrder` and
  ///   re-enable shuffle when `shuffled`; `tracks[previousIndex]` is the entry
  ///   that was playing.
  ///
  /// Like every play it drops the user's pending undo token. The caller
  /// passes ids already checked visible. A list in which every song is an
  /// online one that cannot play throws [AllTracksUnplayable] and changes
  /// nothing but the notice. An empty list throws
  /// [ArgumentError]; a [startIndex] out of range throws [RangeError];
  /// nothing changes in either case.
  Future<ToolPlayResult> playTracksForTool(
    List<TrackId> visible, {
    required String contextLabel,
    int startIndex = 0,
  }) {
    if (visible.isEmpty) {
      return Future.error(ArgumentError.value(visible, 'visible', 'is empty'));
    }
    if (startIndex < 0 || startIndex >= visible.length) {
      return Future.error(RangeError.index(startIndex, visible, 'startIndex'));
    }
    return _startCmd(visible, startIndex, () async {
      final previous = _queue.items.isEmpty ? null : _replacedNow(visible);
      final previousIndex = _queue.current;
      final shuffled = _queue.shuffled;
      await _replaceQueue(
        visible,
        startIndex,
        false,
        PlayContext(PlayContextKind.queue, label: contextLabel),
        asked: false,
      );
      return (
        previous: previous,
        previousIndex: previousIndex,
        shuffled: shuffled,
      );
    }, onRefused: () => throw const AllTracksUnplayable());
  }

  /// Empties the queue and the saved session: nothing is loaded, playback is
  /// stopped, shuffle and repeat stay. No undo. Does nothing on an empty
  /// queue. A database error leaves the queue as it was.
  Future<void> clearQueue() {
    overrulePendingPlays();
    return _cmd(() async {
      if (_queue.items.isEmpty) return;
      final cleared = _replacedNow(null);
      await _repo.replace(const [], _nowMs());
      if (_abandoned) return;
      _queue = QueueState(shuffled: _queue.shuffled, repeat: _queue.repeat);
      _context = null;
      _policy = null;
      _withheldFor = null;
      _intent = PlayIntent.stopped;
      _undo = null;
      _resetPlayback();
      _thaw();
      _saver.writeNow(Duration.zero);
      _writeSetting(contextSetting, null);
      if (!_replacedCtrl.isClosed) _replacedCtrl.add(cleared);
    });
  }

  Future<UndoToken?> cleanup(CleanupKind kind) => _cmd(() async {
    final ids = switch (kind) {
      CleanupKind.duplicates => duplicateEntryIds(_queue),
      CleanupKind.before => entriesBefore(_queue),
      CleanupKind.after => entriesAfter(_queue),
      CleanupKind.allButCurrent => allButCurrent(_queue),
    };
    if (ids.isEmpty) return null;
    // Cleanup never removes the current entry.
    final edit = q.remove(
      _queue,
      ids,
      positionMs: _position.inMilliseconds,
      playing: _intent == PlayIntent.playing,
    );
    await _applyEdit(edit);
    if (_abandoned) return null;
    return _remember(edit.undo);
  });

  UndoToken? _remember(UndoToken? token) {
    _undo = token;
    return token;
  }

  /// Puts removed entries back; ignored when a newer removal or a new queue
  /// replaced [token]. No time limit: the toast that offers it decides how long.
  Future<void> undo(UndoToken token) => _cmd(() async {
    if (!identical(token, _undo)) return;
    final before = _queue.currentItem?.entryId;
    await _applyEdit(q.undo(_queue, token, _keys));
    if (_abandoned) return;
    _thaw();
    _undo = null;
    final now = _queue.currentItem?.entryId;
    if (now != null && now != before) {
      // A stop the app made itself (failure, only gone songs) is undone too.
      final wasFailedStop = _failedStop;
      _failedStop = false;
      _askedEntry = null;
      _atEnd = false;
      _pairedFailureToken = null;
      if (now != _loaded?.entryId) _forceReload = true;
      if (now == token.previousCurrentEntryId) {
        _position = Duration(milliseconds: token.positionMs);
        _startAt = _position;
        _saver.writeNow(_position);
      }
      if (_intent == PlayIntent.stopped || wasFailedStop) {
        _intent = token.wasPlaying ? PlayIntent.playing : PlayIntent.paused;
      }
      _syncRepeatOwner();
    }
  });

  Future<void> move(int entryId, int toIndex) => _cmd(() async {
    await _applyEdit(q.move(_queue, entryId, toIndex, _keys));
  });

  /// Stops the chain and the engine. Safe to call twice.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    // The recorder outlives the controller: end the open listen first, so a
    // rebuilt controller's observation is never ended by this one.
    _listens.observe(null);
    _cancelRamp();
    _cancelPlayTimers();
    _stopStallWatch();
    _endLoading();
    await _closeChainBounded();
    _cancelRamp();
    _cancelPlayTimers();
    _stopStallWatch();
    for (final s in _subs) {
      await s.cancel();
    }
    await _engine?.dispose();
    await _listens.flush();
    await _now.close();
    await _openedPlaying.close();
    await _view.close();
    await _pos.close();
    await _transport.close();
    await _loading.close();
    await _seekCtrl.close();
    await _noticeCtrl.close();
    await _replacedCtrl.close();
    await _trackEndsCtrl.close();
    await _failures.close();
  }

  /// Waits for the chain to drain, bounded by [_disposeBound] so a hung engine
  /// call cannot block [dispose] forever. On timeout, marks the controller
  /// abandoned and freezes persistence so late continuations write nothing.
  Future<void> _closeChainBounded() async {
    final done = Completer<void>();
    final closed = _chain.close();
    unawaited(
      closed.then<void>(
        (_) {
          if (!done.isCompleted) done.complete();
        },
        onError: (Object _, StackTrace _) {
          if (!done.isCompleted) done.complete();
        },
      ),
    );
    final timer = _homeZone.run(
      () => _oneShot(_disposeBound, () {
        if (done.isCompleted) return;
        _log.warning('dispose timed out waiting for the command chain');
        _abandoned = true;
        restoring = true;
        done.complete();
      }),
    );
    try {
      await done.future;
    } finally {
      timer.cancel();
    }
  }
}
