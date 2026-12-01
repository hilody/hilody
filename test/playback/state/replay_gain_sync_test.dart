import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/playback/domain/playback_settings.dart';
import 'package:kanaru/src/playback/domain/playback_views.dart';
import 'package:kanaru/src/playback/domain/queue_logic.dart';
import 'package:kanaru/src/playback/domain/replay_gain.dart';
import 'package:kanaru/src/playback/state/replay_gain_sync.dart';
import 'package:kanaru/src/platform/domain/setting.dart';

import '../../support/memory_settings_store.dart';
import '../support/fake_audio_engine.dart';

final _a = AlbumKey('ed sheeran', 'divide');
final _b = AlbumKey('the weeknd', 'after hours');

const _trackOpts = ReplayGainOptions(mode: 'track', preampDb: 0, clip: 'no');
const _albumOpts = ReplayGainOptions(mode: 'album', preampDb: 0, clip: 'no');

QueueItem _item(int entry, int track) =>
    QueueItem(entryId: entry, trackId: TrackId(track), sortKey: 'a$entry');

QueueView _view(
  List<QueueItem> items,
  int? current, {
  RepeatMode repeat = RepeatMode.off,
}) => QueueView(items: items, current: current, repeat: repeat);

/// Entries 1..n with track ids [tracks].
List<QueueItem> _queue(List<int> tracks) => [
  for (var i = 0; i < tracks.length; i++) _item(i + 1, tracks[i]),
];

void main() {
  late MemorySettingsStore store;
  late StreamController<QueueView> views;
  late FakeAudioEngine engine;
  late ReplayGainSync sync;

  /// Album key of each track id (a missing id has no row: an album of its own).
  late Map<int, AlbumKey?> keys;
  late List<List<TrackId>> asked;

  /// While set, answers wait for it.
  Completer<void>? hold;

  /// While set, loading keys fails with it.
  Object? loadError;

  Future<void> settle() => pumpEventQueue();

  Future<void> set<T>(Setting<T> s, T v) async {
    await store.write(s.key, s.encode(v));
    await settle();
  }

  Future<void> show(QueueView v) async {
    views.add(v);
    await settle();
  }

  Future<void> start({
    ReplayGainMode mode = ReplayGainMode.auto,
    bool attach = true,
  }) async {
    await store.write(replayGainModeSetting.key, mode.name);
    sync = ReplayGainSync(
      settings: store,
      loaded: () => const {},
      load: (ids) async {
        asked.add(ids);
        await hold?.future;
        final error = loadError;
        if (error != null) throw error;
        return [
          for (final id in ids)
            if (keys[id.value] != null)
              TrackInfo(
                id: id,
                title: 'Song ${id.value}',
                status: TrackAvailability.present,
                relPath: 't${id.value}.flac',
                albumKey: keys[id.value],
              ),
        ];
      },
    )..watch(views.stream);
    if (attach) sync.attach(engine);
    await settle();
  }

  setUp(() {
    store = MemorySettingsStore();
    views = StreamController<QueueView>.broadcast();
    engine = FakeAudioEngine();
    keys = {};
    asked = [];
    hold = null;
    loadError = null;
  });

  tearDown(() async {
    await sync.dispose();
    await views.close();
  });

  group('settings', () {
    test('default settings send nothing', () async {
      await start(mode: ReplayGainMode.off);
      await show(_view(_queue([1, 2]), 0));
      expect(engine.replayGains, isEmpty);
    });

    test('a mode change is sent with the preamp and clip', () async {
      await start(mode: ReplayGainMode.off);
      await set(replayGainModeSetting, ReplayGainMode.track);
      expect(engine.replayGains, [_trackOpts]);
    });

    test('preamp and clip changes send the full options', () async {
      await start(mode: ReplayGainMode.album);
      await set(replayGainPreampSetting, 3.0);
      await set(replayGainPreventClippingSetting, false);
      expect(engine.replayGains, [
        _albumOpts,
        const ReplayGainOptions(mode: 'album', preampDb: 3, clip: 'no'),
        const ReplayGainOptions(mode: 'album', preampDb: 3, clip: 'yes'),
      ]);
    });

    test('mode off goes back to the engine default', () async {
      await start(mode: ReplayGainMode.track);
      await set(replayGainModeSetting, ReplayGainMode.off);
      expect(engine.replayGains.last, ReplayGainOptions.engineDefault);
    });

    test('an unrelated key sends nothing', () async {
      await start(mode: ReplayGainMode.track);
      engine.replayGains.clear();
      await store.write('playback.repeat', 'all');
      await settle();
      expect(engine.replayGains, isEmpty);
    });
  });

  group('engines', () {
    test('each new engine gets the wanted options at once', () async {
      await start(mode: ReplayGainMode.track, attach: false);
      final first = FakeAudioEngine();
      final second = FakeAudioEngine();
      sync.attach(first);
      sync.attach(second);
      await settle();
      expect(first.replayGains, [_trackOpts]);
      expect(second.replayGains, [_trackOpts]);
    });

    test('a new engine at the default is not called', () async {
      await start(mode: ReplayGainMode.off, attach: false);
      sync.attach(engine);
      await settle();
      expect(engine.replayGains, isEmpty);
    });

    test('a failing engine does not throw out of the sync', () async {
      await start(mode: ReplayGainMode.off);
      engine.replayGainError = StateError('mpv gone');
      await set(replayGainModeSetting, ReplayGainMode.track);
      expect(engine.replayGains, [_trackOpts]);
    });
  });

  group('auto', () {
    test('album for consecutive tracks of one album', () async {
      keys = {1: _a, 2: _a, 3: _a};
      await start();
      await show(_view(_queue([1, 2, 3]), 1));
      expect(engine.replayGains.last, _albumOpts);
    });

    test('track in a mixed queue', () async {
      keys = {1: _a, 2: _b, 3: _a};
      await start();
      await show(_view(_queue([1, 2, 3]), 1));
      expect(engine.replayGains.last, _trackOpts);
    });

    test('track for a one-track queue on repeat all', () async {
      keys = {1: _a};
      await start();
      await show(_view(_queue([1]), 0, repeat: RepeatMode.all));
      expect(engine.replayGains.last, _trackOpts);
    });

    test('the same track queued twice in a row is not a run', () async {
      keys = {1: _a, 2: _b};
      await start();
      final items = [_item(1, 1), _item(2, 1), _item(3, 2)];
      await show(_view(items, 0));
      expect(engine.replayGains.last, _trackOpts);
    });

    test('a track without an album is track gain', () async {
      keys = {};
      await start();
      await show(_view(_queue([1, 2, 3]), 1));
      expect(engine.replayGains.last, _trackOpts);
    });

    test('the keys of previous, current, next and next+1 are asked', () async {
      keys = {1: _a, 2: _a, 3: _a, 4: _a, 5: _a};
      await start();
      await show(_view(_queue([1, 2, 3, 4, 5]), 1));
      final ids = asked.expand((l) => l).map((i) => i.value).toSet();
      expect(ids, {1, 2, 3, 4});
    });

    test('unknown keys: track gain now, album once the answer comes', () async {
      keys = {1: _a, 2: _a};
      final gate = Completer<void>();
      hold = gate;
      await start();
      await show(_view(_queue([1, 2]), 0));
      expect(engine.replayGains, [_trackOpts]);
      gate.complete();
      await settle();
      expect(engine.replayGains, [_trackOpts, _albumOpts]);
    });

    test('the decision is kept across queue edits and shuffle', () async {
      keys = {1: _a, 2: _a, 3: _b};
      await start();
      await show(_view(_queue([1, 2, 3]), 0));
      expect(engine.replayGains.last, _albumOpts);
      engine.replayGains.clear();
      // The next track is taken away (clear others), then the order changes.
      await show(_view([_item(1, 1)], 0));
      await show(_view([_item(1, 1), _item(3, 3)], 0));
      await show(_view([_item(3, 3), _item(1, 1)], 1, repeat: RepeatMode.all));
      expect(engine.replayGains, isEmpty);
    });

    test('a new current entry decides again', () async {
      keys = {1: _a, 2: _a, 3: _b};
      await start();
      await show(_view(_queue([1, 2, 3]), 0));
      await show(_view(_queue([1, 2, 3]), 2));
      expect(engine.replayGains, [_trackOpts, _albumOpts, _trackOpts]);
    });

    test('repeat one keeps the turn: nothing is sent again', () async {
      keys = {1: _a, 2: _a};
      await start();
      await show(_view(_queue([1, 2]), 0));
      engine.replayGains.clear();
      await show(_view(_queue([1, 2]), 0, repeat: RepeatMode.one));
      expect(engine.replayGains, isEmpty);
    });

    test('a late answer after the turn is decided changes nothing', () async {
      keys = {1: _a, 2: _a};
      await start();
      await show(_view(_queue([1, 2]), 0));
      expect(engine.replayGains.last, _albumOpts);
      engine.replayGains.clear();
      // The keys change under the open turn, and fresh answers arrive.
      keys[2] = _b;
      sync.tracksChanged();
      await settle();
      expect(engine.replayGains, isEmpty);
    });

    test(
      'a key that fails to load gives track gain, logged, no throw',
      () async {
        keys = {1: _a, 2: _a};
        loadError = StateError('db closed');
        final records = <LogRecord>[];
        final sub = Logger.root.onRecord.listen(records.add);
        addTearDown(sub.cancel);
        await start();
        await show(_view(_queue([1, 2]), 0));
        expect(engine.replayGains, [_trackOpts]);
        expect(records.where((r) => r.level >= Level.WARNING), isNotEmpty);
      },
    );

    test('a 40-track album never flips to track gain at an advance', () async {
      keys = {for (var i = 1; i <= 40; i++) i: _a};
      await start();
      final items = _queue([for (var i = 1; i <= 40; i++) i]);
      await show(_view(items, 0));
      expect(engine.replayGains.last, _albumOpts);
      engine.replayGains.clear();
      for (var i = 1; i < 40; i++) {
        await show(_view(items, i));
      }
      expect(engine.replayGains, isEmpty);
    });

    test('a mode change to auto decides at once', () async {
      keys = {1: _a, 2: _a};
      await start(mode: ReplayGainMode.track);
      await show(_view(_queue([1, 2]), 0));
      expect(engine.replayGains.last, _trackOpts);
      await set(replayGainModeSetting, ReplayGainMode.auto);
      expect(engine.replayGains.last, _albumOpts);
    });

    test('a preamp change keeps the decision of the turn', () async {
      keys = {1: _a, 2: _a};
      await start();
      await show(_view(_queue([1, 2]), 0));
      await set(replayGainPreampSetting, 6.0);
      expect(
        engine.replayGains.last,
        const ReplayGainOptions(mode: 'album', preampDb: 6, clip: 'no'),
      );
    });

    test('a change of the tracks table asks the keys again', () async {
      keys = {1: _a, 2: _b};
      await start();
      await show(_view(_queue([1, 2]), 0));
      expect(engine.replayGains.last, _trackOpts);
      asked.clear();
      sync.tracksChanged();
      await settle();
      expect(asked, isNotEmpty);
    });

    test(
      'after a change of the tracks table the next turn has its keys',
      () async {
        keys = {1: _a, 2: _a, 3: _a, 4: _a};
        await start();
        final items = _queue([1, 2, 3, 4]);
        await show(_view(items, 1));
        expect(engine.replayGains.last, _albumOpts);
        asked.clear();
        sync.tracksChanged();
        await settle();
        final ids = asked.expand((l) => l).map((i) => i.value).toSet();
        expect(ids, {1, 2, 3, 4});
        engine.replayGains.clear();
        await show(_view(items, 2));
        expect(engine.replayGains, isEmpty);
      },
    );
  });

  test('dispose cancels the subscriptions', () async {
    keys = {1: _a, 2: _a};
    await start(mode: ReplayGainMode.off);
    await sync.dispose();
    await set(replayGainModeSetting, ReplayGainMode.track);
    await show(_view(_queue([1, 2]), 0));
    expect(engine.replayGains, isEmpty);
    expect(views.hasListener, isFalse);
  });
}
