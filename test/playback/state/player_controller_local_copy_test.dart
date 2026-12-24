import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/local_copy_resolver.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/domain/sleep_policies.dart';
import 'package:path/path.dart' as p;

import '../support/controller_harness.dart';
import '../support/fake_local_copies.dart';
import '../support/fake_remote_playback.dart';
import 'player_controller_restore_test.dart' show saveSession;

/// [count] cloud tracks; those in [kept] have a copy.
Future<({Harness h, FakeLocalCopies copies, List<TrackId> ids})> _make(
  Set<int> kept, {
  Future<void> Function(Harness h, List<TrackId> ids)? prepare,
  int count = 3,
}) async {
  final data = Directory.systemTemp.createTempSync('copies');
  addTearDown(() => data.deleteSync(recursive: true));
  final offline = Directory(p.join(data.path, localCopiesDirName))
    ..createSync();
  final copies = FakeLocalCopies();
  final ids = <TrackId>[];
  late Harness h;
  h = await Harness.create(
    tracks: 0,
    remoteTracks: count,
    remote: _CloudPort(),
    wrapResolver: (real) =>
        LocalCopyResolver(real, h.db, copies: copies, dataDir: data.path),
    prepare: (created) async {
      h = created;
      ids.addAll(created.tracks);
      // The harness rows are plugin rows: make their source a cloud account.
      await created.db.customStatement(
        "UPDATE sources SET kind = '${SourceKind.subsonic}' "
        "WHERE kind = '${SourceKind.plugin}'",
      );
      for (final i in kept) {
        final id = ids[i].value;
        File(p.join(offline.path, '$id.flac')).writeAsBytesSync([1]);
        copies.ready[id] = LocalCopyFile(fileName: '$id.flac', format: 'flac');
      }
      await prepare?.call(created, ids);
    },
  );
  addTearDown(h.close);
  return (h: h, copies: copies, ids: ids);
}

/// The fake port, answering with cloud streams.
class _CloudPort extends FakeRemotePlayback {
  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async => RemoteStream(
    fakeRemoteUri('cloud', ref.locator),
    ref.durationMs,
    origin: ref.origin,
    sourceName: 'Cloud',
  );
}

Future<void> _settle(Harness h) async {
  await h.settle();
  await h.settle();
}

void main() {
  test('a kept track plays from its file with the format to pin', () async {
    final w = await _make({0, 1});
    await w.h.play();
    await _settle(w.h);

    final current = w.h.engine.loads.single;
    expect(current.remote, isFalse);
    expect(current.path, endsWith('/offline/${w.ids[0].value}.flac'));
    expect(current.format, 'flac');
    expect(w.h.engine.nexts.single!.format, 'flac');
  });

  test('a current copy that does not open plays from the stream', () async {
    final w = await _make({0});
    await w.h.play();
    await _settle(w.h);

    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);

    expect(w.copies.broken, [w.ids[0].value]);
    expect(w.h.engine.loads, hasLength(2));
    expect(w.h.engine.loads.last.remote, isTrue);
    expect(w.h.c.queueState.current, 0);
    expect(w.h.c.intent, PlayIntent.playing);
    expect(w.h.notices, isEmpty);
  });

  test('a copy that fails while playing goes on at the same place', () async {
    final w = await _make({0});
    await w.h.play();
    await _settle(w.h);
    w.h.engine.emit(
      EngineLoaded(w.h.loadedToken, const Duration(seconds: 200)),
    );
    await _settle(w.h);
    w.h.engine.tickPosition(const Duration(seconds: 40));
    await w.h.pumpTicks();

    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);

    expect(w.h.engine.loads.last.remote, isTrue);
    expect(w.h.engine.lastStart, const Duration(seconds: 40));
  });

  test('a handed next copy that does not open plays from the stream, not '
      'skipped', () async {
    final w = await _make({1});
    await w.h.play();
    await _settle(w.h);
    final next = w.h.engine.nexts.single!;
    expect(next.format, 'flac');
    w.h.engine.emit(
      EngineLoaded(w.h.loadedToken, const Duration(seconds: 200)),
    );
    await _settle(w.h);

    w.h.engine.emit(EngineFailed(next.token, 'gone'));
    await _settle(w.h);

    expect(w.copies.broken, [w.ids[1].value]);
    expect(w.h.c.queueState.current, 1);
    expect(w.h.engine.loads.last.remote, isTrue);
    expect(w.h.engine.loads.last.token.entryId, next.token.entryId);
    expect(w.h.notices, isEmpty);
  });

  /// The current entry opens, then the handed-over copy does not: what mpv
  /// reports after the current one played to its end.
  Future<void> nextCopyFails(Harness h) async {
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
    await _settle(h);
    h.engine.emit(EngineFailed(h.engine.nexts.last!.token, 'gone'));
    await _settle(h);
  }

  test('a next copy that does not open still counts the ended song for '
      '"stop after 3 songs"', () async {
    final w = await _make({1}, count: 4);
    await w.h.c.setSleepStopPolicy(TracksPolicy(3));
    await w.h.play();
    await _settle(w.h);
    await nextCopyFails(w.h);
    expect(w.h.c.queueState.current, 1);
    expect(w.h.c.intent, PlayIntent.playing);

    // Song 2 ends: two of three are over, so nothing may follow song 3.
    w.h.engine.emit(
      EngineLoaded(w.h.loadedToken, const Duration(seconds: 200)),
    );
    await _settle(w.h);
    final third = w.h.engine.nexts.last!.token;
    w.h.engine.emit(EngineAdvanced(third));
    w.h.engine.emit(EngineLoaded(third, const Duration(seconds: 200)));
    await _settle(w.h);
    expect(w.h.c.queueState.current, 2);
    w.h.engine.emit(EngineEnded(third));
    await _settle(w.h);
    expect(w.h.c.intent, PlayIntent.paused);
  });

  test('a repeat copy that does not open uses up one play of the counted '
      'repeat', () async {
    final w = await _make({0});
    await w.h.play();
    await _settle(w.h);
    await w.h.c.setRepeatTimes(2);
    await _settle(w.h);
    await nextCopyFails(w.h);

    expect(w.h.c.queueState.current, 0);
    expect((await w.h.c.queueView.first).repeatTimes, 1);
    expect(w.h.engine.loads.last.remote, isTrue);
  });

  test('a stream that fails too is skipped as usual, without looping on the '
      'copy', () async {
    final w = await _make({0});
    await w.h.play();
    await _settle(w.h);
    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);
    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);

    expect(w.copies.broken, hasLength(1));
    expect(w.h.notices.whereType<TrackFailed>(), hasLength(1));
    expect(w.h.c.queueState.current, 1);
  });

  test('a restored copy that does not open: Play streams it', () async {
    final w = await _make({0}, prepare: (h, ids) => saveSession(h, current: 0));
    await _settle(w.h);
    expect(w.h.engine.loads.single.format, 'flac');

    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);
    expect(w.h.engine.loads, hasLength(1), reason: 'a stream waits for Play');
    expect(w.h.notices, isEmpty);

    await w.h.c.play();
    await _settle(w.h);
    expect(w.h.engine.loads.last.remote, isTrue);
    expect(w.h.engine.lastStart, const Duration(seconds: 30));
    expect(w.h.c.queueState.current, 0);
  });

  test('a copy that appears leaves the handed next alone', () async {
    final w = await _make({});
    await w.h.play();
    await _settle(w.h);
    final calls = w.h.engine.commands.length;

    w.copies.ready[w.ids[1].value] = LocalCopyFile(
      fileName: '${w.ids[1].value}.flac',
      format: 'flac',
    );
    await w.h.c.setRepeat(w.h.c.queueState.repeat);
    await _settle(w.h);
    expect(w.h.engine.commands, hasLength(calls));
  });
}
