import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/waveform.dart';
import 'package:hilody/src/playback/state/waveform_loader.dart';

import '../support/fake_waveform_repository.dart';

Ready _ready(int seed) =>
    Ready(Uint8List.fromList([seed, seed + 1, seed + 2]), 3000);

String _path(TrackId id) => '/music/${id.value}.flac';

WaveformWant _want(int current, [int? next]) => WaveformWant(
  currentEntry: current,
  currentTrack: TrackId(current),
  nextEntry: next,
  nextTrack: next == null ? null : TrackId(next),
);

class _Harness {
  _Harness({int memory = 8}) {
    loader = WaveformLoader(
      repository: repo,
      pathOf: (id) async {
        await pathGates[id]?.future;
        return hasFile(id) ? _path(id) : null;
      },
      memoryEntries: memory,
    );
  }

  final repo = FakeWaveformRepository();
  bool Function(TrackId) hasFile = (_) => true;
  final pathGates = <TrackId, Completer<void>>{};
  late final WaveformLoader loader;
  final wants = StreamController<WaveformWant>();
  final views = <WaveformView>[];
  StreamSubscription<WaveformView>? sub;

  void watch() => sub = loader.watch(wants.stream).listen(views.add);

  Future<void> want(WaveformWant w) async {
    wants.add(w);
    await pumpEventQueue(times: 8);
  }

  Future<void> finish(int track, WaveformResult r) async {
    repo.loadOf(_path(TrackId(track))).finish(r);
    await pumpEventQueue(times: 8);
  }

  Future<void> close() async {
    await sub?.cancel();
    // Never listened to: closing would wait for a listener.
    unawaited(wants.close());
  }
}

void main() {
  test('nothing is decoded until somebody watches', () async {
    final h = _Harness();
    h.wants.add(_want(1, 2));
    await pumpEventQueue(times: 8);
    expect(h.repo.loads, isEmpty);
    await h.close();
  });

  test('current first, then next, one job at a time', () async {
    final h = _Harness()..watch();
    await h.want(_want(1, 2));
    expect(h.repo.started, [_path(const TrackId(1))]);
    await h.finish(1, _ready(1));
    expect(h.repo.started, [_path(const TrackId(1)), _path(const TrackId(2))]);
    await h.finish(2, _ready(2));
    expect(h.repo.loads.length, 2);
    await h.close();
  });

  test('the bar is flat first, then fades in with the levels', () async {
    final h = _Harness()..watch();
    await h.want(_want(1));
    expect(h.views.last.entryId, 1);
    expect(h.views.last.levels, isNull);
    expect(h.views.last.status, WaveformStatus.computing);
    await h.finish(1, _ready(5));
    final view = h.views.last;
    expect(view.entryId, 1);
    expect(view.levels, [5, 6, 7]);
    expect(view.durationMs, 3000);
    expect(view.status, WaveformStatus.ready);
    await h.close();
  });

  test('levels already on disk show at once, without a job', () async {
    final h = _Harness();
    h.repo.cached[_path(const TrackId(1))] = _ready(9);
    h.watch();
    await h.want(_want(1));
    expect(h.views.last.levels, [9, 10, 11]);
    expect(h.views.last.status, WaveformStatus.ready);
    expect(h.repo.loads, isEmpty);
    await h.close();
  });

  test('a prefetched next entry is instant when it becomes current', () async {
    final h = _Harness()..watch();
    await h.want(_want(1, 2));
    await h.finish(1, _ready(1));
    await h.finish(2, _ready(2));
    await h.want(_want(2, 3));
    expect(h.views.last.entryId, 2);
    expect(h.views.last.status, WaveformStatus.ready);
    expect(h.views.last.levels, [2, 3, 4]);
    await h.close();
  });

  test('a job for an entry that is no longer wanted is cancelled', () async {
    final h = _Harness()..watch();
    await h.want(_want(1, 2));
    final first = h.repo.loadOf(_path(const TrackId(1)));
    await h.want(_want(3, 4));
    expect(first.cancelled, isTrue);
    expect(h.repo.started.last, _path(const TrackId(3)));
    await h.close();
  });

  test('a job that is still wanted keeps running', () async {
    final h = _Harness()..watch();
    await h.want(_want(1, 2));
    final first = h.repo.loadOf(_path(const TrackId(1)));
    // Skip to the next: entry 2 is current, 1 is gone; but 2 was only next.
    await h.want(_want(1, 5));
    expect(first.cancelled, isFalse);
    await h.close();
  });

  test('the last watcher going away cancels the running job', () async {
    final h = _Harness()..watch();
    await h.want(_want(1, 2));
    final job = h.repo.loadOf(_path(const TrackId(1)));
    await h.sub!.cancel();
    await pumpEventQueue(times: 8);
    expect(job.cancelled, isTrue);
    expect(h.repo.loads.length, 1);
    await h.wants.close();
  });

  test('a retry waits for a new entry or a new view', () async {
    final h = _Harness()..watch();
    await h.want(_want(1));
    await h.finish(1, const RetryLater());
    // The queue changed around the entry; the same entry is not retried.
    await h.want(_want(1, 2));
    await h.finish(2, _ready(2));
    expect(h.repo.started.where((p) => p.endsWith('/1.flac')).length, 1);
    await h.close();

    // A new view (the seek bar mounted again) tries again.
    h.repo.loads.clear();
    final again = WaveformLoader(
      repository: h.repo,
      pathOf: (id) async => _path(id),
    );
    final wants = StreamController<WaveformWant>();
    final sub = again.watch(wants.stream).listen((_) {});
    wants.add(_want(1));
    await pumpEventQueue(times: 8);
    expect(h.repo.started, [_path(const TrackId(1))]);
    await sub.cancel();
    await wants.close();
  });

  test(
    'an entry cancelled for moving on is tried again when it returns',
    () async {
      final h = _Harness()..watch();
      await h.want(_want(1));
      await h.want(_want(2));
      expect(h.repo.loadOf(_path(const TrackId(1))).cancelled, isTrue);
      await h.finish(2, _ready(2));
      await h.want(_want(1));
      expect(h.repo.started.where((p) => p.endsWith('/1.flac')).length, 2);
      await h.close();
    },
  );

  test('a file with no waveform stays flat and is not decoded again', () async {
    final h = _Harness()..watch();
    await h.want(_want(1, 2));
    await h.finish(1, const NoWaveform());
    expect(h.views.last.levels, isNull);
    expect(h.views.last.status, WaveformStatus.none);
    await h.finish(2, _ready(2));
    await h.want(_want(2, 1));
    expect(h.repo.started.where((p) => p.endsWith('/1.flac')).length, 1);
    await h.close();
  });

  test('a track without a local file is flat and skipped', () async {
    final h = _Harness()..hasFile = (id) => id.value != 1;
    h.watch();
    await h.want(_want(1, 2));
    expect(h.views.last.entryId, 1);
    expect(h.views.last.levels, isNull);
    expect(h.views.last.status, WaveformStatus.none);
    expect(h.repo.started, [_path(const TrackId(2))]);
    await h.close();
  });

  test('the memory keeps the latest few results only', () async {
    final h = _Harness(memory: 2)..watch();
    await h.want(_want(1));
    await h.finish(1, _ready(1));
    await h.want(_want(2));
    await h.finish(2, _ready(2));
    await h.want(_want(3));
    await h.finish(3, _ready(3));
    // 1 was evicted: back to it, a load starts again (the disk is empty).
    await h.want(_want(1));
    expect(h.repo.started.where((p) => p.endsWith('/1.flac')).length, 2);
    // 3 is still in memory.
    await h.want(_want(3));
    expect(h.repo.started.where((p) => p.endsWith('/3.flac')).length, 1);
    expect(h.views.last.status, WaveformStatus.ready);
    await h.close();
  });

  test('a failing path lookup means no local file', () async {
    final h = _Harness();
    final loader = WaveformLoader(
      repository: h.repo,
      pathOf: (id) async =>
          id.value == 1 ? throw StateError('db gone') : _path(id),
    );
    final views = <WaveformView>[];
    final sub = loader.watch(h.wants.stream).listen(views.add);
    h.wants.add(_want(1, 2));
    await pumpEventQueue(times: 8);
    expect(views.last.entryId, 1);
    expect(views.last.levels, isNull);
    expect(views.last.status, WaveformStatus.none);
    expect(h.repo.started, [_path(const TrackId(2))]);
    await sub.cancel();
  });

  test('the memory is keyed by file version, not by path', () async {
    final h = _Harness()..watch();
    await h.want(_want(1));
    await h.finish(1, _ready(1));
    // The file changed on disk: the old result must not answer for it.
    h.repo.changed.add(_path(const TrackId(1)));
    await h.want(_want(2));
    await h.finish(2, _ready(2));
    await h.want(_want(1));
    expect(h.repo.started.where((p) => p.endsWith('/1.flac')).length, 2);
    await h.close();
  });

  test('nothing playing is a view without an entry', () async {
    final h = _Harness()..watch();
    await h.want(_want(1));
    await h.want(WaveformWant.none);
    expect(h.views.last.entryId, isNull);
    expect(h.views.last.status, WaveformStatus.none);
    await h.close();
  });

  test('a non-local current entry is none with zero loads', () async {
    final h = _Harness()..hasFile = (_) => false;
    h.watch();
    await h.want(_want(1));
    expect(h.views.last.status, WaveformStatus.none);
    expect(h.repo.loads, isEmpty);
    await h.close();
  });

  test('a temporary failure of the current entry shows none', () async {
    final h = _Harness()..watch();
    await h.want(_want(1));
    expect(h.views.last.status, WaveformStatus.computing);
    await h.finish(1, const RetryLater());
    expect(h.views.last.entryId, 1);
    expect(h.views.last.status, WaveformStatus.none);
    expect(h.views.last.levels, isNull);
    await h.close();
  });

  test('a next entry that timed out is none at once when current', () async {
    final h = _Harness()..watch();
    await h.want(_want(1, 2));
    await h.finish(1, _ready(1));
    await h.finish(2, const RetryLater());
    final loads = h.repo.loads.length;
    await h.want(_want(2, 3));
    expect(h.views.last.entryId, 2);
    expect(h.views.last.status, WaveformStatus.none);
    expect(h.repo.started.where((p) => p.endsWith('/2.flac')).length, 1);
    expect(h.repo.loads.length, loads + 1); // only the new next entry (3)
    await h.close();
  });

  test('back to an entry that failed is none with no new load', () async {
    final h = _Harness()..watch();
    await h.want(_want(1));
    await h.finish(1, const RetryLater());
    await h.want(_want(2));
    await h.finish(2, _ready(2));
    final loads = h.repo.loads.length;
    await h.want(_want(1));
    expect(h.views.last.entryId, 1);
    expect(h.views.last.status, WaveformStatus.none);
    expect(h.repo.loads.length, loads);
    await h.close();
  });

  test('a job cancelled because the queue moved is not a failure', () async {
    final h = _Harness()..watch();
    await h.want(_want(1));
    await h.want(_want(2));
    expect(h.repo.loadOf(_path(const TrackId(1))).cancelled, isTrue);
    // Nothing said "none" for entry 1 after the cancel.
    expect(h.views.where((v) => v.entryId == 1).map((v) => v.status), [
      WaveformStatus.computing,
    ]);
    await h.finish(2, _ready(2));
    await h.want(_want(1));
    expect(h.views.last.status, WaveformStatus.computing);
    expect(h.repo.started.where((p) => p.endsWith('/1.flac')).length, 2);
    await h.close();
  });

  test('a new session tries a failed entry again', () async {
    final h = _Harness()..watch();
    await h.want(_want(1));
    await h.finish(1, const RetryLater());
    await h.close();
    final again = WaveformLoader(
      repository: h.repo,
      pathOf: (id) async => _path(id),
    );
    final wants = StreamController<WaveformWant>();
    final views = <WaveformView>[];
    final sub = again.watch(wants.stream).listen(views.add);
    wants.add(_want(1));
    await pumpEventQueue(times: 8);
    expect(views.last.status, WaveformStatus.computing);
    expect(h.repo.started.where((p) => p.endsWith('/1.flac')).length, 2);
    await sub.cancel();
    await wants.close();
  });

  test(
    'a prefetch that fails while the entry change is decided is none',
    () async {
      final h = _Harness()..watch();
      await h.want(_want(1, 2));
      await h.finish(1, _ready(1));
      // Same turn: the queue moves to 2 and the prefetch of 2 times out.
      h.wants.add(_want(2, 3));
      h.repo.loadOf(_path(const TrackId(2))).finish(const RetryLater());
      await pumpEventQueue(times: 8);
      expect(h.views.last.entryId, 2);
      expect(h.views.last.status, WaveformStatus.none);
      expect(h.repo.started.where((p) => p.endsWith('/2.flac')).length, 1);
      await h.close();
    },
  );

  test(
    'a result that lands while the entry change is decided is kept',
    () async {
      final h = _Harness()..watch();
      await h.want(_want(1, 2));
      await h.finish(1, _ready(1));
      // The disk lookup for entry 2 is held open while its job finishes.
      final gate = h.repo.peekGate = Completer<void>();
      h.wants.add(_want(2, 3));
      await pumpEventQueue(times: 8);
      h.repo.loadOf(_path(const TrackId(2))).finish(_ready(2));
      await pumpEventQueue(times: 8);
      gate.complete();
      await pumpEventQueue(times: 8);
      expect(h.views.last.entryId, 2);
      expect(h.views.last.status, WaveformStatus.ready);
      expect(h.views.last.levels, [2, 3, 4]);
      await h.close();
    },
  );

  test('a newer want arriving during a path lookup still decodes', () async {
    final h = _Harness();
    final gateA = Completer<void>();
    h.repo.cached[_path(const TrackId(1))] = _ready(1);
    h.pathGates[const TrackId(2)] = gateA;
    h.watch();
    await h.want(_want(1, 2));
    expect(h.repo.loads, isEmpty);
    await h.want(_want(3));
    gateA.complete();
    await pumpEventQueue(times: 8);
    expect(h.repo.started, [_path(const TrackId(3))]);
    await h.close();
  });

  test('closing while cacheKey awaits does not start a decode', () async {
    final h = _Harness();
    final gate = Completer<void>();
    var keyCalls = 0;
    h.repo.onCacheKey = (path) async {
      if (path == _path(const TrackId(1)) && ++keyCalls == 3) {
        await gate.future;
      }
    };
    h.watch();
    await h.want(_want(1));
    expect(keyCalls, 3);
    expect(h.repo.loads, isEmpty);
    await h.close();
    gate.complete();
    await pumpEventQueue(times: 8);
    expect(h.repo.loads, isEmpty);
  });

  test(
    'a newer want arriving while cacheKey awaits drops the superseded decode',
    () async {
      final h = _Harness();
      final gate = Completer<void>();
      var keyCalls = 0;
      h.repo.onCacheKey = (path) async {
        if (path == _path(const TrackId(1)) && ++keyCalls == 3) {
          await gate.future;
        }
      };
      h.watch();
      await h.want(_want(1));
      expect(keyCalls, 3);
      expect(h.repo.loads, isEmpty);
      await h.want(_want(2));
      gate.complete();
      await pumpEventQueue(times: 8);
      expect(h.repo.started, [_path(const TrackId(2))]);
      await h.close();
    },
  );
}
