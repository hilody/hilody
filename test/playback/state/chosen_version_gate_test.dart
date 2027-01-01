import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';

import '../support/fake_remote_playback.dart';
import '../support/start_guard_world.dart';

/// The Free limit against a chosen version, with the player's real gate. The
/// port answers a stream for a locked source too, as the real one does while
/// it does not know yet.
void main() {
  late StartGuardWorld w;

  Future<void> open({bool unknown = false}) async {
    w = StartGuardWorld(
      more: [
        remotePlaybackProvider.overrideWithValue(FakeRemotePlayback()),
        if (unknown)
          startLockedIdsProvider.overrideWithValue(
            () => Completer<Set<String>>().future,
          ),
      ],
    );
    await w.open(
      wait: unknown
          ? const Duration(milliseconds: 20)
          : const Duration(seconds: 5),
    );
    await w.install(startGuardInstall);
    await w.install(startGuardSecondInstall);
    await w.install(startGuardThirdInstall);
    await w.settle();
    addTearDown(w.close);
  }

  Future<void> choose(
    String from,
    String item,
    TrackId version,
    String target,
  ) => w.db.customStatement(
    'INSERT INTO play_matches (from_install, item_id, track_uid, '
    'target_install, chosen, updated_at) '
    "SELECT '$from', '$item', uid, '$target', 1, 1 FROM tracks "
    'WHERE id = ${version.value}',
  );

  /// The stream the song [id] gets from the player's resolver.
  Future<Uri> streamOf(TrackId id) async {
    final got = await w.container.read(playableResolverProvider).resolve([id]);
    return (got[id]! as RemoteStream).uri;
  }

  test(
    'a version does not open a locked source, in either direction',
    () async {
      await open();
      // A song of the locked source with a version on an open one.
      await choose(
        startGuardThirdInstall,
        'Levitating0',
        w.online[0],
        startGuardInstall,
      );
      // A song of an open source with a version on the locked one.
      await choose(
        startGuardInstall,
        'Shape of You1',
        w.third[1],
        startGuardThirdInstall,
      );

      expect(
        await streamOf(w.third[0]),
        fakeRemoteUri(startGuardThirdInstall, 'Levitating0'),
      );
      expect(
        await streamOf(w.online[1]),
        fakeRemoteUri(startGuardInstall, 'Shape of You1'),
      );

      // With Pro both play the chosen version.
      w.plugins.license.set(LicenseStatus.granted);
      await w.settle();
      expect(
        await streamOf(w.third[0]),
        fakeRemoteUri(startGuardInstall, 'Shape of You0'),
      );
      expect(
        await streamOf(w.online[1]),
        fakeRemoteUri(startGuardThirdInstall, 'Levitating1'),
      );
    },
  );

  test('a source state that does not load keeps the song', () async {
    await open(unknown: true);
    await choose(
      startGuardInstall,
      'Shape of You0',
      w.online[1],
      startGuardInstall,
    );
    expect(
      await streamOf(w.online[0]),
      fakeRemoteUri(startGuardInstall, 'Shape of You0'),
    );
  });
}
