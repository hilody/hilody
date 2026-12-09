import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/tables.dart' show PluginsCompanion;
import 'package:kanaru/src/extension/domain/license.dart';
import 'package:kanaru/src/media/domain/remote_sources.dart';
import 'package:kanaru/src/media/domain/remote_track_info.dart';
import 'package:kanaru/src/online/data/playback/remote_playback_impl.dart';
import 'package:kanaru/src/online/data/run/streaming_run_client.dart';
import 'package:kanaru/src/online/state/online_playback_providers.dart';
import 'package:kanaru/src/playback/domain/playable.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/plugins/state/remote_sources_provider.dart';
import 'package:kanaru/src/plugins/state/streaming_slot_preference.dart';

import '../../lyrics/support/fake_plugin_runner.dart';
import '../../plugins/data/store_test_support.dart' show testInstallId;
import '../../plugins/state/remote_sources_support.dart';
import '../tracks/tracks_test_support.dart' show repoSource;
import 'support/proxy_net.dart';

/// `RemoteSources` is the player's answer in lists. These tests run both on
/// the same plugin rows: the removed / account half against the real
/// `OnlineRemotePlayback.urlFor`, the Free lock half against the real
/// `StreamingGate.lockedIds()`.
void main() {
  late SourceWorld w;
  late ProviderSubscription<RemoteSources> sources;

  final a = testInstallId(1);
  final b = testInstallId(2);
  final c = testInstallId(3);

  Future<void> start() async {
    w = SourceWorld();
    sources = w.container.listen(remoteSourcesProvider, (_, _) {});
    addTearDown(() async {
      sources.close();
      await w.dispose();
    });
  }

  /// The rows and the activity reach the provider through streams; this lets
  /// them arrive. Nothing waits for a particular answer.
  Future<void> settle() => pumpEventQueue(times: 200);

  group('removed and account against urlFor', () {
    late OnlineRemotePlayback player;

    Future<void> startPlayer() async {
      await start();
      player = OnlineRemotePlayback(
        rows: w.container.read(pluginRowsProvider),
        runs: StreamingRunClient(FakePluginRunner(), run: <R>(f) async => f()),
        http: proxyTestClient(() => 0).client,
        // The lock half is the next group's.
        lockedIds: () async => const {},
      );
      addTearDown(player.close);
    }

    /// What the player says about [song]: playable, or its removed notice.
    Future<TrackSourceState> playerSays(RemoteTrackInfo song) async {
      final playable = await player.urlFor(
        RemoteTrackRef(
          sourceId: song.sourceId,
          installId: song.installId,
          account: song.account,
          locator: song.locator,
          durationMs: 180000,
        ),
      );
      return switch (playable) {
        RemoteStream() => TrackSourceState.available,
        Unplayable(reason: UnplayableReason.sourceRemoved) =>
          TrackSourceState.removed,
        _ => fail('the player answered $playable'),
      };
    }

    /// The rule and the player on [songs], which must agree on each one and
    /// give [expected] (known from how the rows were written).
    Future<void> expectBoth(
      String step,
      Map<RemoteTrackInfo, TrackSourceState> expected,
    ) async {
      await settle();
      for (final MapEntry(key: song, value: want) in expected.entries) {
        final rule = sources.read().stateOf(song);
        final played = await playerSays(song);
        expect(
          rule,
          played,
          reason: '$step: rule and player differ for ${song.account}',
        );
        expect(rule, want, reason: '$step: ${song.account}');
      }
    }

    for (final (label, source) in [
      ('repository', repoSource),
      ('file', fileSource),
      ('link', linkSource),
    ]) {
      test('$label install: install, remove, reinstall', () async {
        await startPlayer();
        final isRepo = source == repoSource;
        const foreign = 'install:999999';

        final first = await w.install(a, source: source);
        final old = w.songOf(first);
        final foreignSong = RemoteTrackInfo(
          sourceId: 1,
          installId: a,
          account: foreign,
          locator: 'song-1',
        );
        // A song written before the plugin was a repository one (or the
        // other way round): the other kind of account never matches.
        final otherKind = RemoteTrackInfo(
          sourceId: 1,
          installId: a,
          account: isRepo ? 'install:5' : null,
          locator: 'song-1',
        );
        await expectBoth('installed', {
          old: TrackSourceState.available,
          foreignSong: TrackSourceState.removed,
          otherKind: TrackSourceState.removed,
        });

        await w.remove(a);
        await expectBoth('removed', {
          old: TrackSourceState.removed,
          foreignSong: TrackSourceState.removed,
        });

        final second = await w.install(a, source: source);
        final fresh = w.songOf(second);
        await expectBoth('reinstalled', {
          old: isRepo ? TrackSourceState.available : TrackSourceState.removed,
          fresh: TrackSourceState.available,
          foreignSong: TrackSourceState.removed,
          otherKind: TrackSourceState.removed,
        });
        expect(sources.read().returnsOnReinstall(old), isRepo);
      });
    }

    test('a plugin that is not installed at all is removed for both', () async {
      await startPlayer();
      final ghost = RemoteTrackInfo(
        sourceId: 1,
        installId: c,
        account: null,
        locator: 'song-1',
      );
      await w.install(a);
      await expectBoth('no row', {ghost: TrackSourceState.removed});
    });

    test('unreadable manifest: the one named difference', () async {
      await startPlayer();
      final row = await w.install(a);
      final song = w.songOf(row);
      await expectBoth('readable', {song: TrackSourceState.available});

      await (w.db.update(
        w.db.plugins,
      )..where((t) => t.installId.equals(a))).write(
        PluginsCompanion(
          manifestJson: const Value('not json'),
          updatedAt: Value(row.updatedAt + 1),
        ),
      );
      await settle();
      expect(
        w.container
            .read(pluginRowsProvider)
            .manifestOf((await w.container.read(pluginRowsProvider).byId(a))!),
        isNull,
        reason: 'the stored manifest no longer reads',
      );
      expect(sources.read().stateOf(song), TrackSourceState.available);
      expect(await playerSays(song), TrackSourceState.removed);
    });
  });

  group('lock against StreamingGate.lockedIds', () {
    /// Every live plugin of [ids] with the state the rule gives its song,
    /// against the ids the real gate locks now.
    Future<void> expectGate(String step, List<String> ids) async {
      await settle();
      final gateLocked = await w.container.read(onlineStreamingLocksProvider)();
      final ruleLocked = <String>{};
      for (final id in ids) {
        final row = (await w.container.read(pluginRowsProvider).byId(id))!;
        final state = sources.read().stateOf(w.songOf(row));
        if (!row.isLive) {
          expect(state, TrackSourceState.removed, reason: '$step: $id');
        } else if (state == TrackSourceState.locked) {
          ruleLocked.add(id);
        } else {
          expect(state, TrackSourceState.available, reason: '$step: $id');
        }
      }
      expect(ruleLocked, gateLocked, reason: step);
    }

    test('Free, oldest first, a preference, Pro, a missing folder', () async {
      await start();
      await w.install(a);
      await w.install(b, source: secondRepoSource);
      await w.install(
        c,
        source: const PluginSource.link('https://example.com/third.zip'),
      );
      final ids = [a, b, c];
      Future<Set<String>> gateLocked() =>
          w.container.read(onlineStreamingLocksProvider)();

      await expectGate('free, no preference', ids);
      expect(await gateLocked(), {
        c,
      }, reason: 'the oldest two hold the slots: the case is not vacuous');

      await w.container
          .read(streamingSlotPreferenceNotifierProvider.notifier)
          .set([c]);
      await expectGate('c used last', ids);
      expect(await gateLocked(), {b});

      await w.container
          .read(streamingSlotPreferenceNotifierProvider.notifier)
          .set([c, b]);
      await expectGate('c then b used last', ids);
      expect(await gateLocked(), {a});

      w.license.set(LicenseStatus.granted);
      await expectGate('pro', ids);
      expect(await gateLocked(), isEmpty);

      w.license.set(LicenseStatus.locked);
      await w.container
          .read(streamingSlotPreferenceNotifierProvider.notifier)
          .set(const []);
      await expectGate('free again', ids);

      // A recent plugin loses its folder: the slot goes to the oldest plugin
      // whose folder is there. The rule reads it from a real scan.
      await w.container
          .read(streamingSlotPreferenceNotifierProvider.notifier)
          .set([c]);
      await w.loseFolder(c);
      expect(await w.scan(), {c}, reason: 'the scan finds the lost folder');
      await expectGate('recent folder missing', ids);
      expect(await gateLocked(), {c});

      await w.remove(a);
      await expectGate('oldest removed', ids);
      expect(await gateLocked(), isEmpty);
    });

    test('a plugin installed again is newer than one that stayed', () async {
      await start();
      await w.install(a);
      await w.install(b, source: secondRepoSource);
      await w.install(
        c,
        source: const PluginSource.link('https://example.com/third.zip'),
      );
      await w.remove(a);
      await w.install(a);
      // `a` has the smaller id but the newer install: `b` and `c` hold the
      // slots, and `a` is the third.
      await expectGate('a installed again', [a, b, c]);
      expect(await w.container.read(onlineStreamingLocksProvider)(), {a});
    });

    test('a removed plugin takes no slot and the rest are rechecked', () async {
      await start();
      await w.install(a);
      await w.install(b, source: secondRepoSource);
      await w.install(
        c,
        source: const PluginSource.link('https://example.com/third.zip'),
      );
      await expectGate('three plugins', [a, b, c]);
      expect(await w.container.read(onlineStreamingLocksProvider)(), {c});
      await w.remove(a);
      await expectGate('first removed', [a, b, c]);
      expect(await w.container.read(onlineStreamingLocksProvider)(), isEmpty);
    });
  });
}
