import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/chosen_version_resolver.dart';
import 'package:hilody/src/playback/data/local_copy_resolver.dart';
import 'package:hilody/src/playback/data/playable_resolver.dart';
import 'package:hilody/src/playback/data/start_guard.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/domain/sleep_policies.dart';
import 'package:path/path.dart' as p;

import '../../database/support/test_db.dart';
import '../support/controller_harness.dart';
import '../support/fake_local_copies.dart';
import '../support/fake_remote_playback.dart';
import 'player_controller_restore_test.dart' show saveSession;

/// [count] cloud tracks; those in [kept] have a copy.
Future<({Harness h, FakeLocalCopies copies, List<TrackId> ids})> _make(
  Set<int> kept, {
  Future<void> Function(Harness h, List<TrackId> ids)? prepare,
  int count = 3,
  FakeRemotePlayback? port,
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
    remote: port ?? _CloudPort(),
    wrapResolver: (real) => LocalCopyResolver(
      real,
      h.db,
      copies: copies,
      dataDir: data.path,
      // Answered without real disk waits, so settling covers it.
      typeOf: (path) async =>
          FileSystemEntity.typeSync(path, followLinks: false),
    ),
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
        File(p.join(offline.path, '$id.flac'))
            .writeAsBytesSync('fLaC'.codeUnits);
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
  /// The account cannot stream at all (signed out).
  bool cannotStream = false;

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async => cannotStream
      ? const Unplayable(UnplayableReason.remote)
      : RemoteStream(
          fakeRemoteUri('cloud', ref.locator),
          ref.durationMs,
          origin: ref.origin,
          sourceName: 'Cloud',
        );
}

File _fileOf(Harness h) => File(h.engine.loads.last.path);

Future<void> _opens(Harness h) async {
  h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
  await _settle(h);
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

    expect(w.h.engine.loads, hasLength(2));
    expect(w.h.engine.loads.last.remote, isTrue);
    expect(w.copies.broken, isEmpty, reason: 'nothing blames the file yet');
    await _opens(w.h);
    expect(w.copies.broken, [w.ids[0].value]);
    expect(w.h.c.queueState.current, 0);
    expect(w.h.c.intent, PlayIntent.playing);
    expect(w.h.notices, isEmpty);
  });

  test('a failure reported for an opened copy goes on at the same place (the '
      'mpv tracker reports a file that dies later as ended)', () async {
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

    expect(w.h.c.queueState.current, 1);
    expect(w.h.engine.loads.last.remote, isTrue);
    expect(w.h.engine.loads.last.token.entryId, next.token.entryId);
    await _opens(w.h);
    expect(w.copies.broken, [w.ids[1].value]);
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
    await w.h.playUnasked();
    await _settle(w.h);
    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);
    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);

    expect(w.copies.broken, isEmpty);
    expect(w.h.notices.whereType<TrackFailed>(), hasLength(1));
    expect(w.h.c.queueState.current, 1);
  });

  test(
    'the asked song stays asked when its copy and then its stream fail',
    () async {
      final w = await _make({0});
      await w.h.play();
      await _settle(w.h);
      w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
      await _settle(w.h);
      w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
      await _settle(w.h);

      expect(w.h.notices.whereType<StoppedAtFailure>(), hasLength(1));
      expect(w.h.c.queueState.current, 0);
      expect(w.h.c.intent, PlayIntent.paused);
    },
  );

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

  test('a copy that is gone from the disk is reported without waiting for the '
      'stream', () async {
    final w = await _make({0});
    await w.h.play();
    await _settle(w.h);
    _fileOf(w.h).deleteSync();
    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);

    expect(w.copies.broken, [w.ids[0].value]);
  });

  test('a copy that fails with the network down pauses in place and reports '
      'nothing', () async {
    final port = _CloudPort()
      ..fallback = const RemoteFailure(
        RemoteFailureKind.offline,
        origin: CloudOrigin('u1', kind: SourceKind.subsonic),
        sourceName: 'Cloud',
      );
    final w = await _make({0}, port: port);
    await w.h.play();
    await _settle(w.h);
    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);
    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);

    expect(w.h.notices.whereType<PausedOffline>(), hasLength(1));
    expect(w.h.c.queueState.current, 0);
    expect(w.h.c.intent, PlayIntent.paused);
    expect(w.copies.broken, isEmpty);
  });

  test(
    'current and next copies both lost in one snapshot both stream',
    () async {
      final w = await _make({0, 1});
      await w.h.play();
      await _settle(w.h);
      final current = w.h.loadedToken;
      final next = w.h.engine.nexts.last!.token;
      final lost = File(w.h.engine.nexts.last!.path);
      _fileOf(w.h).deleteSync();
      lost.deleteSync();
      w.h.engine.emitFailedThenAdvanced(current, next, nextFails: true);
      await _settle(w.h);

      expect(w.h.c.queueState.current, 0);
      expect(w.h.engine.loads.last.remote, isTrue);
      expect(w.h.engine.nexts.last!.remote, isTrue);
      expect(w.h.notices, isEmpty);
    },
  );

  test('a restored copy that does not open with no stream to fall back on '
      'stays, and nothing is written', () async {
    final port = _CloudPort()..cannotStream = true;
    final w = await _make(
      {0},
      port: port,
      prepare: (h, ids) => saveSession(h, current: 0),
    );
    await _settle(w.h);
    final entry = w.h.settings.read('playback.queue.current_entry');
    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);

    expect(w.h.c.queueState.current, 0);
    expect(w.h.engine.loads, hasLength(1));
    expect(w.h.notices, isEmpty);
    expect(w.h.settings.read('playback.queue.current_entry'), entry);
    expect(w.h.settings.read('playback.position_ms'), 30000);
    expect(w.copies.broken, isEmpty);
  });

  test('without a network, passes to the next kept track', () async {
    final port = _CloudPort();
    final w = await _make({0, 3}, port: port, count: 4);
    await w.h.play();
    await _settle(w.h);
    await _opens(w.h);
    final next = w.h.engine.nexts.last!.token;
    port.fallback = const RemoteFailure(
      RemoteFailureKind.offline,
      origin: CloudOrigin('u1', kind: SourceKind.subsonic),
      sourceName: 'Cloud',
    );
    w.h.engine.emit(EngineAdvanced(next));
    await _settle(w.h);
    w.h.engine.emit(EngineFailed(next, 'gone'));
    await _settle(w.h);

    expect(w.h.c.queueState.current, 3);
    expect(w.h.engine.loads.last.format, 'flac');
    expect((w.h.notices.single as TrackSkipped).count, 2);
  });

  test('a new map with new objects for every copy reloads nothing', () async {
    final w = await _make({0, 1});
    await w.h.play();
    await _settle(w.h);
    final calls = w.h.engine.commands.length;

    w.copies.ready = {
      for (final MapEntry(:key, :value) in w.copies.ready.entries)
        key: LocalCopyFile(fileName: value.fileName, format: value.format),
    };
    w.copies.changed();
    await w.h.c.setRepeat(w.h.c.queueState.repeat);
    await _settle(w.h);
    expect(w.h.engine.commands, hasLength(calls));
  });

  test(
    'a cloud track without a length gets the one its copy measured',
    () async {
      final w = await _make(
        {0},
        prepare: (h, ids) => h.db.customStatement(
          'UPDATE tracks SET duration_ms = NULL WHERE id = ${ids[0].value}',
        ),
      );
      await w.h.play();
      await _settle(w.h);
      await _opens(w.h);

      final row = await w.h.db
          .customSelect(
            'SELECT duration_ms FROM tracks WHERE id = ${w.ids[0].value}',
          )
          .getSingle();
      expect(row.read<int>('duration_ms'), 200000);
    },
  );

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

  test('a lapse while a copy plays: it goes on and the next kept song plays '
      'from its copy', () async {
    CloudSourceBlock? block;
    final data = Directory.systemTemp.createTempSync('copies');
    addTearDown(() => data.deleteSync(recursive: true));
    final offline = Directory(p.join(data.path, localCopiesDirName))
      ..createSync();
    final copies = FakeLocalCopies();
    late Harness h;
    h = await Harness.create(
      tracks: 0,
      remoteTracks: 3,
      remote: _CloudPort(),
      wrapResolver: (_) => LocalCopyResolver(
        LocalPlayableResolver(
          h.db,
          remote: _CloudPort(),
          blockOf: (_) => block,
        ),
        h.db,
        copies: copies,
        dataDir: data.path,
        typeOf: (path) async =>
            FileSystemEntity.typeSync(path, followLinks: false),
        lapsed: (_) => true,
      ),
      prepare: (created) async {
        h = created;
        await h.db.customStatement(
          "UPDATE sources SET kind = '${SourceKind.subsonic}' "
          "WHERE kind = '${SourceKind.plugin}'",
        );
        for (final id in created.tracks) {
          File(p.join(offline.path, '${id.value}.flac'))
              .writeAsBytesSync('fLaC'.codeUnits);
          copies.ready[id.value] = LocalCopyFile(
            fileName: '${id.value}.flac',
            format: 'flac',
          );
        }
      },
    );
    addTearDown(h.close);
    await h.play();
    await _settle(h);
    await _opens(h);

    block = CloudSourceBlock.locked;
    await _settle(h);
    expect(h.engine.loads, hasLength(1), reason: 'the current one stays');

    await h.c.next();
    await _settle(h);
    await h.c.next();
    await _settle(h);
    expect(h.c.queueState.current, 2);
    expect(h.engine.loads.last.remote, isFalse);
    expect(h.engine.loads.last.path, endsWith('${h.tracks[2].value}.flac'));
    expect(h.notices, isEmpty);
  });

  test('a chosen cloud version that was downloaded plays from its file, and '
      'from the stream when the file will not open', () async {
    final data = Directory.systemTemp.createTempSync('copies');
    addTearDown(() => data.deleteSync(recursive: true));
    final offline = Directory(p.join(data.path, localCopiesDirName))
      ..createSync();
    final copies = FakeLocalCopies();
    late Harness h;
    late int version;
    h = await Harness.create(
      tracks: 0,
      remoteTracks: 1,
      remote: _CloudPort(),
      // As the app wraps them: the chosen version outside the local copies.
      wrapResolver: (real) => ChosenVersionResolver(
        LocalCopyResolver(
          real,
          h.db,
          copies: copies,
          dataDir: data.path,
          typeOf: (path) async =>
              FileSystemEntity.typeSync(path, followLinks: false),
        ),
        h.db,
        sources: () async =>
            StartSources(sources: RemoteSources.unknown, locked: const {}),
      ),
      prepare: (created) async {
        h = created;
        final cloud = await addSource(created.db, kind: SourceKind.subsonic);
        version = await addTrack(
          created.db,
          cloud,
          locator: 'v',
          status: TrackStatus.remote,
        );
        await created.db.customStatement(
          'UPDATE tracks SET in_library = 1 WHERE id = $version',
        );
        await created.db.customStatement(
          'INSERT INTO play_matches (from_install, item_id, track_uid, chosen, '
          "updated_at) SELECT 'inst-1', 'r0', uid, 1, 1 FROM tracks "
          'WHERE id = $version',
        );
        File(p.join(offline.path, '$version.flac'))
            .writeAsBytesSync('fLaC'.codeUnits);
        copies.ready[version] = LocalCopyFile(
          fileName: '$version.flac',
          format: 'flac',
        );
      },
    );
    addTearDown(h.close);
    await h.play();
    await _settle(h);

    expect(h.engine.loads.single.path, endsWith('/offline/$version.flac'));
    h.engine.emit(EngineFailed(h.loadedToken, 'gone'));
    await _settle(h);
    expect(h.engine.loads.last.remote, isTrue);
    expect(h.engine.loads.last.path, contains('/v'));
  });

  test('a chosen version refused when it opens stops on the song: its own '
      'source is not tried', () async {
    late Harness h;
    h = await Harness.create(
      tracks: 1,
      remoteTracks: 1,
      remote: FakeRemotePlayback()
        ..fallback = const RemoteFailure(
          RemoteFailureKind.track,
          origin: PluginOrigin('inst-2'),
          sourceName: 'Other',
          cause: RemoteFailureCause.restricted,
        ),
      wrapResolver: (real) => ChosenVersionResolver(
        real,
        h.db,
        sources: () async =>
            StartSources(sources: RemoteSources.unknown, locked: const {}),
      ),
      prepare: (created) async {
        h = created;
        final other = await addSource(
          created.db,
          kind: SourceKind.plugin,
          root: 'inst-2',
        );
        final version = await addTrack(
          created.db,
          other,
          locator: 'v',
          status: TrackStatus.remote,
        );
        await created.db.customStatement(
          'INSERT INTO play_matches (from_install, item_id, track_uid, '
          "target_install, chosen, updated_at) SELECT 'inst-1', 'r0', uid, "
          "'inst-2', 1, 1 FROM tracks WHERE id = $version",
        );
      },
    );
    addTearDown(h.close);
    await h.play();
    await _settle(h);
    expect(h.engine.loads.single.path, contains('/inst-2/v'));
    h.engine.emit(EngineFailed(h.loadedToken, 'gone'));
    await _settle(h);
    expect(h.engine.loads, hasLength(1));
    expect(h.c.queueState.currentItem?.trackId, h.tracks.first);
    expect(
      h.notices.single,
      isA<StoppedAtFailure>().having(
        (n) => n.failure.sourceName,
        'the source that refused',
        'Other',
      ),
    );
  });
}
