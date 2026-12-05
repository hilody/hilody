import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/remote_duration_store.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

Future<int?> _durationOf(Harness h, TrackId id) async =>
    (await h.db
            .customSelect(
              'SELECT duration_ms FROM tracks WHERE id = ?',
              variables: [Variable.withInt(id.value)],
            )
            .getSingle())
        .read<int?>('duration_ms');

Future<Harness> _make({
  int? remoteDurationMs,
  int remote = 2,
  int locals = 0,
}) async {
  final h = await Harness.create(
    tracks: locals,
    remoteTracks: remote,
    remoteDurationMs: remoteDurationMs,
    remote: FakeRemotePlayback(),
  );
  addTearDown(h.close);
  return h;
}

Future<void> _loaded(Harness h, Duration d, {EngineToken? token}) async {
  h.engine.emit(EngineLoaded(token ?? h.loadedToken, d));
  await h.settle();
  await h.settle();
}

void main() {
  test('stores the measured length of a remote row without one', () async {
    final h = await _make();
    await h.play();
    await h.settle();
    await _loaded(h, const Duration(minutes: 4, seconds: 20));
    expect(await _durationOf(h, h.tracks[0]), 260000);
    expect(await _durationOf(h, h.tracks[1]), isNull);
  });

  test('never overwrites a length the row has', () async {
    final h = await _make(remoteDurationMs: 200000);
    await h.play();
    await h.settle();
    await _loaded(h, const Duration(seconds: 300));
    expect(await _durationOf(h, h.tracks[0]), 200000);
  });

  test('does not touch a local row', () async {
    final h = await _make(remote: 0, locals: 2);
    await h.play();
    await h.settle();
    await _loaded(h, const Duration(seconds: 300));
    expect(await _durationOf(h, h.tracks[0]), isNull);
  });

  test('ignores a zero length and an absurd one', () async {
    final h = await _make();
    await h.play();
    await h.settle();
    await _loaded(h, Duration.zero);
    expect(await _durationOf(h, h.tracks[0]), isNull);
    await _loaded(h, const Duration(hours: 30));
    expect(await _durationOf(h, h.tracks[0]), isNull);
  });

  test('a later event for the same entry does not write again', () async {
    final stored = <TrackId>[];
    final h = await Harness.create(
      tracks: 0,
      remoteTracks: 1,
      remoteDurationMs: null,
      remote: FakeRemotePlayback(),
      durations: _Spy(stored),
    );
    addTearDown(h.close);
    await h.play();
    await h.settle();
    final token = h.loadedToken;
    await _loaded(h, const Duration(seconds: 100), token: token);
    await _loaded(h, const Duration(seconds: 150), token: token);
    expect(stored, hasLength(1));
  });

  test('switching entries writes each length to its own track', () async {
    final h = await _make();
    await h.play();
    await h.settle();
    final first = h.loadedToken;
    await h.c.next();
    await h.settle();
    await h.settle();
    final second = h.loadedToken;
    expect(second.entryId, isNot(first.entryId));
    // The first entry's event arrives late: it is dropped (old token).
    h.engine.emit(EngineLoaded(first, const Duration(seconds: 111)));
    await _loaded(h, const Duration(seconds: 222), token: second);
    expect(await _durationOf(h, h.tracks[0]), isNull);
    expect(await _durationOf(h, h.tracks[1]), 222000);
  });

  test('a failed store is retried on the next load of the track', () async {
    final stored = <TrackId>[];
    final h = await Harness.create(
      tracks: 0,
      remoteTracks: 2,
      remoteDurationMs: null,
      remote: FakeRemotePlayback(),
      durations: _Spy(stored, failFirst: true),
    );
    addTearDown(h.close);
    await h.play();
    await h.settle();
    await _loaded(h, const Duration(seconds: 5));
    expect(stored, [h.tracks[0]]);
    // Playback went on: the entry is loaded and current.
    expect(h.c.queueState.current, 0);

    await h.c.next();
    await h.settle();
    await h.c.previous();
    await h.settle();
    await h.settle();
    await _loaded(h, const Duration(seconds: 5));
    expect(stored.where((t) => t == h.tracks[0]), hasLength(2));
  });

  test('a handed-over next track gets its own length', () async {
    final stored = <TrackId>[];
    final h = await Harness.create(
      tracks: 0,
      remoteTracks: 2,
      remoteDurationMs: null,
      remote: FakeRemotePlayback(),
      durations: _Spy(stored),
    );
    addTearDown(h.close);
    await h.play();
    await h.settle();
    await h.settle();
    final first = h.engine.loads.single.token;
    final handed = h.engine.nexts.last!.token;
    await _loaded(h, const Duration(seconds: 100), token: first);
    h.engine.emit(EngineAdvanced(handed));
    await _loaded(h, const Duration(seconds: 200), token: handed);
    expect(stored, [h.tracks[0], h.tracks[1]]);
  });
}

class _Spy implements RemoteDurationStore {
  _Spy(this.ids, {this.failFirst = false});
  final List<TrackId> ids;
  bool failFirst;

  @override
  Future<void> storeIfMissing(TrackId id, int durationMs) async {
    ids.add(id);
    if (failFirst) {
      failFirst = false;
      throw StateError('db closed');
    }
  }
}
