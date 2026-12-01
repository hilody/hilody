import 'dart:async';

import 'package:logging/logging.dart';

import '../../media/domain/track_id.dart';
import '../../media/domain/track_info.dart';
import '../../platform/domain/setting.dart';
import '../../platform/domain/settings_store.dart';
import '../domain/audio_engine.dart';
import '../domain/playback_settings.dart';
import '../domain/playback_views.dart';
import '../domain/queue_neighbours.dart';
import '../domain/queue_state.dart';
import '../domain/replay_gain.dart';
import '../domain/sleep_policies.dart'
    show AlbumKnown, AlbumLookupResult, AlbumUnknown;
import 'album_key_cache.dart';

final _log = Logger('ReplayGainSync');

/// Keeps the ReplayGain options of the engine right: for the three settings
/// and, in Tự động, for the track that plays.
///
/// A turn starts when the current queue entry changes (a track starts, a jump,
/// an advance, the current entry removed). Tự động decides once per turn
/// whether the track is in a run of one album (album gain) or not (track
/// gain); queue edits, clear-others, shuffle and repeat changes that keep the
/// current entry keep that decision. While a key the decision needs is not
/// known the track gain is sent at once and the turn stays open: an answer
/// decides again, and once decided nothing in the turn changes it. A late
/// answer can therefore move a track from track to album gain a moment after
/// it started; prefetching the keys of the neighbours makes that rare.
///
/// The engine is created lazily by the controller, so the sync is told about
/// each new engine through [attach], which sends the wanted options at once.
class ReplayGainSync {
  ReplayGainSync({
    required SettingsStore settings,
    required this.loaded,
    required this.load,
    Stopwatch? clock,
  }) : _settings = settings,
       _clock = clock ?? (Stopwatch()..start()) {
    _read();
    _wanted = _optionsNow();
    _settingsSub = settings.changes.listen((key) {
      if (_keys.contains(key)) _onSettings();
    });
  }

  static final _keys = {
    replayGainModeSetting.key,
    replayGainPreampSetting.key,
    replayGainPreventClippingSetting.key,
  };

  final SettingsStore _settings;
  final Stopwatch _clock;

  /// The infos already in memory, and a loader for the rest (album keys).
  final Map<TrackId, TrackInfo> Function() loaded;
  final Future<List<TrackInfo>> Function(List<TrackId> ids) load;
  late final AlbumKeyCache _albums = AlbumKeyCache(
    loaded: loaded,
    load: load,
    onAnswer: _onAnswer,
  );

  StreamSubscription<Object?>? _settingsSub;
  StreamSubscription<Object?>? _viewSub;
  AudioEngine? _engine;
  bool _disposed = false;

  var _mode = ReplayGainMode.off;
  var _preamp = 0.0;
  var _preventClipping = true;
  late ReplayGainOptions _wanted;

  /// What the current engine was last given; a new engine starts at mpv's
  /// defaults, so default settings never call it.
  var _handed = ReplayGainOptions.engineDefault;

  QueueView _view = const QueueView();
  int? _entry;
  int _turn = 0;

  /// The turn is decided: later key answers change nothing.
  bool _decided = false;

  /// Album decision of this turn (Tự động).
  bool _albumRun = false;

  /// When the turn that has not been sent yet started, for the log line.
  int? _turnStartedMs;

  /// Follows [views] (the controller's queue view).
  void watch(Stream<QueueView> views) {
    _viewSub?.cancel();
    _viewSub = views.listen(_onView);
  }

  /// A new engine: it gets the wanted options at once.
  void attach(AudioEngine engine) {
    if (_disposed) return;
    _engine = engine;
    _handed = ReplayGainOptions.engineDefault;
    _send();
  }

  /// The tracks table changed: kept keys may be stale.
  void tracksChanged() {
    if (_disposed) return;
    _albums.reset();
    if (_mode != ReplayGainMode.auto) return;
    if (!_decided) _decide();
    _prefetch();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _engine = null;
    _albums.dispose();
    await _settingsSub?.cancel();
    await _viewSub?.cancel();
  }

  void _read() {
    _mode = readSetting(_settings, replayGainModeSetting);
    _preamp = readSetting(_settings, replayGainPreampSetting);
    _preventClipping = readSetting(_settings, replayGainPreventClippingSetting);
  }

  ReplayGainOptions _optionsNow() => replayGainOptionsFor(
    _mode,
    _preamp,
    _preventClipping,
    albumRun: _albumRun,
  );

  void _onSettings() {
    if (_disposed) return;
    final before = _mode;
    _read();
    if (_mode == ReplayGainMode.auto && before != ReplayGainMode.auto) {
      // The setting is a user action: the playing track may change level now.
      _decided = false;
      _albumRun = false;
      _decide();
      _prefetch();
    } else {
      _apply();
    }
  }

  void _onView(QueueView view) {
    if (_disposed) return;
    _view = view;
    final cur = view.current;
    final entry = cur != null && cur >= 0 && cur < view.items.length
        ? view.items[cur].entryId
        : null;
    if (entry != _entry) {
      _entry = entry;
      _turn++;
      _decided = false;
      _albumRun = false;
      _turnStartedMs = _clock.elapsedMilliseconds;
      if (_mode == ReplayGainMode.auto) _decide();
      _turnStartedMs = null;
    } else if (_mode == ReplayGainMode.auto && !_decided) {
      _decide();
    }
    if (_mode == ReplayGainMode.auto) _prefetch();
  }

  void _onAnswer() {
    if (_disposed || _mode != ReplayGainMode.auto || _decided) return;
    _decide();
  }

  AlbumLookupResult _lookup(TrackId id) => _albums.lookup(id);

  /// The neighbour items of the current entry, without the entry itself (a
  /// one-track queue on repeat all, the same track queued twice in a row).
  ({QueueItem? previous, QueueItem? next}) _around(QueueItem current) {
    final n = neighboursOf(_view.items, _view.current, _view.repeat);
    QueueItem? pick(Neighbour x) =>
        x is KnownNeighbour &&
            x.item.entryId != current.entryId &&
            x.item.trackId != current.trackId
        ? x.item
        : null;
    return (previous: pick(n.previous), next: pick(n.next));
  }

  /// Decides album or track for the open turn. Missing keys that could still
  /// make a run leave the turn open with track gain.
  void _decide() {
    final cur = _view.current;
    if (cur == null || cur < 0 || cur >= _view.items.length) {
      _decided = true;
      _albumRun = false;
      _apply();
      return;
    }
    final current = _view.items[cur];
    final around = _around(current);
    final key = _lookup(current.trackId);
    if (key is! AlbumKnown) {
      _albumRun = false;
      _decided = false;
      _apply();
      return;
    }
    final prev = around.previous == null
        ? null
        : _lookup(around.previous!.trackId);
    final next = around.next == null ? null : _lookup(around.next!.trackId);
    _albumRun = isAlbumRun(
      key.key,
      prev is AlbumKnown ? prev.key : null,
      next is AlbumKnown ? next.key : null,
    );
    // A track without a key is an album of its own; a run found is final;
    // otherwise a neighbour still unknown could make one.
    _decided =
        key.key == null ||
        _albumRun ||
        (prev is! AlbumUnknown && next is! AlbumUnknown);
    _apply();
  }

  /// Asks for the keys of previous, current, next and the one after next.
  void _prefetch() {
    final cur = _view.current;
    if (cur == null || cur < 0 || cur >= _view.items.length) return;
    final items = _view.items;
    final n = neighboursOf(items, cur, _view.repeat);
    final ids = <TrackId>[items[cur].trackId];
    if (n.previous case KnownNeighbour(:final item)) ids.add(item.trackId);
    if (n.next case KnownNeighbour(:final item)) {
      ids.add(item.trackId);
      final at = items.indexWhere((e) => e.entryId == item.entryId);
      if (at >= 0) {
        final after = neighboursOf(items, at, _view.repeat).next;
        if (after is KnownNeighbour) ids.add(after.item.trackId);
      }
    }
    _albums.want([
      for (final id in ids)
        if (_lookup(id) is AlbumUnknown) id,
    ]);
  }

  void _apply() {
    final options = _optionsNow();
    if (options == _wanted) return;
    _wanted = options;
    _send();
  }

  void _send() {
    final engine = _engine;
    if (engine == null) return;
    final options = _wanted;
    if (options == _handed) return;
    _handed = options;
    final turn = _turn;
    final startedMs = _turnStartedMs;
    _turnStartedMs = null;
    unawaited(
      Future.sync(() => engine.setReplayGain(options)).then(
        (_) {
          if (startedMs == null) return;
          final took = _clock.elapsedMilliseconds - startedMs;
          _log.fine(
            'replaygain-sync: turn $turn sent ${options.mode} in $took ms '
            '(sync-to-set time, not the gapless window)',
          );
        },
        onError: (Object e, StackTrace st) =>
            _log.warning('ReplayGain not sent: $e', e, st),
      ),
    );
  }
}
