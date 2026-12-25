import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/local_file_check.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/player_controller.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/shell/state/scan_recheck.dart';

import '../support/controller_harness.dart';

void main() {
  /// The first file does not open: it is passed over and T1 plays.
  Future<(Harness, Set<String>)> skippedFirst() async {
    final gone = <String>{};
    final h = await Harness.create(
      tracks: 2,
      fileCheck: (path) async => gone.any(path.endsWith)
          ? LocalFileState.missing
          : LocalFileState.found,
    );
    addTearDown(h.close);
    await h.playUnasked();
    await h.settle();
    final path = h.engine.loads.last.uri;
    gone.add(Uri.parse(path).path.split('/').last);
    h.engine.emit(EngineFailed(h.loadedToken, 'could not open the file'));
    await h.settle();
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
    await h.settle();
    await h.c.setRepeat(RepeatMode.all);
    await h.settle();
    return (h, gone);
  }

  test('a file that is back loses its reason and is picked again', () async {
    final (h, gone) = await skippedFirst();
    final marks = await h.c.failures.first;
    expect(marks.keys, [h.tracks.first]);
    expect(marks.values.single.kind, PlayFailureKind.fileMissing);
    final loads = h.engine.loads.length;
    expect(h.engine.nexts.last?.uri, isNot(h.engine.loads.first.uri));

    gone.clear();
    await h.c.recheckFiles();
    await h.settle();

    expect(await h.c.failures.first, isEmpty);
    expect(h.engine.nexts.last?.uri, h.engine.loads.first.uri);
    expect(h.engine.loads, hasLength(loads), reason: 'nothing starts to play');
  });

  test('a file still gone keeps its reason', () async {
    final (h, _) = await skippedFirst();
    await h.c.recheckFiles();
    await h.settle();
    expect((await h.c.failures.first).keys, [h.tracks.first]);
    expect(h.engine.nexts.last?.uri, isNot(h.engine.loads.first.uri));
  });

  test('a stopped song stays stopped after its file is back', () async {
    final (h, gone) = await skippedFirst();
    await h.c.setRepeat(RepeatMode.off);
    await h.settle();
    h.engine.emit(EngineFailed(h.loadedToken, 'could not open the file'));
    await h.settle();
    expect(h.c.intent, PlayIntent.paused);
    final loads = h.engine.loads.length;

    gone.clear();
    await h.c.recheckFiles();
    await h.settle();

    expect(h.c.intent, PlayIntent.paused);
    expect(h.engine.loads, hasLength(loads));
  });

  test('a scan never cuts the song that plays', () async {
    final (h, gone) = await skippedFirst();
    // The scan marked the playing song as gone; mpv still reads it.
    await h.markMissing(h.tracks[1]);
    final loads = h.engine.loads.length;
    final current = h.c.queueState.currentItem!.trackId;

    gone.clear();
    await h.c.recheckFiles();
    await h.settle();

    expect(await h.c.failures.first, isEmpty);
    expect(h.c.queueState.currentItem!.trackId, current);
    expect(h.engine.loads, hasLength(loads));
  });

  test('a file that could not be read keeps its reason', () async {
    final h = await Harness.create(tracks: 2);
    addTearDown(h.close);
    await h.playUnasked();
    await h.settle();
    h.engine.emit(EngineFailed(h.loadedToken, 'could not open the file'));
    await h.settle();

    await h.c.recheckFiles();
    await h.settle();

    final mark = (await h.c.failures.first)[h.tracks.first];
    expect(mark?.kind, PlayFailureKind.fileUnreadable);
  });

  test('the permission is back: the reason goes, nothing plays', () async {
    var state = LocalFileState.noPermission;
    final h = await Harness.create(tracks: 2, fileCheck: (_) async => state);
    addTearDown(h.close);
    await h.playUnasked();
    await h.settle();
    h.engine.emit(EngineFailed(h.loadedToken, 'could not open the file'));
    await h.settle();
    final mark = (await h.c.failures.first)[h.tracks.first];
    expect(mark?.kind, PlayFailureKind.noPermission);
    final loads = h.engine.loads.length;

    await h.c.recheckFiles();
    await h.settle();
    expect((await h.c.failures.first).keys, [h.tracks.first]);

    state = LocalFileState.found;
    await h.c.recheckFiles();
    await h.settle();
    expect(await h.c.failures.first, isEmpty);
    expect(h.engine.loads, hasLength(loads));
  });

  test('a finished scan asks the player again, only once it exists', () async {
    for (final created in [false, true]) {
      final scans = StreamController<ScanStatus>.broadcast();
      addTearDown(scans.close);
      final player = _Player();
      final container = ProviderContainer(
        overrides: [
          scanStatusProvider.overrideWith((ref) => scans.stream),
          playerCreatedProvider.overrideWithValue(created),
          playerControllerProvider.overrideWithValue(player),
        ],
      );
      addTearDown(container.dispose);
      container.listen(scanRecheckProvider, (_, _) {});
      scans.add(const ScanIdle());
      scans.add(
        ScanFinished(
          tracks: 1,
          albums: 1,
          artists: 1,
          added: 0,
          at: DateTime(2026),
        ),
      );
      await pumpEventQueue();
      expect(player.rechecks, created ? 1 : 0);
    }
  });
}

class _Player extends Fake implements PlayerController {
  int rechecks = 0;

  @override
  Future<void> recheckFiles() async => rechecks++;
}
