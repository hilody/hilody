import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/ai/ui/track_actions.dart';
import 'package:kanaru/src/library/domain/history/history_models.dart';
import 'package:kanaru/src/library/state/history/history_actions.dart';
import 'package:kanaru/src/extension/domain/license.dart';
import 'package:kanaru/src/media/domain/remote_sources.dart';
import 'package:kanaru/src/media/domain/remote_track_info.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/playback/data/track_info_rows.dart';
import 'package:kanaru/src/playback/domain/play_intent.dart';
import 'package:kanaru/src/playback/domain/playable.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/plugins/data/install/streaming_gate.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/plugins/state/remote_sources_provider.dart';
import 'package:kanaru/src/plugins/state/streaming_slot_preference.dart';

import '../support/controller_harness.dart' show ctx;
import '../support/start_guard_world.dart';

void main() {
  late StartGuardWorld w;
  tearDown(() => w.close());

  Future<bool> play(List<TrackId> ids) =>
      w.container.read(playbackCommandsProvider).playTracks(ids, context: ctx);

  /// The install ids the player's own gate locks now.
  Future<Set<String>> locked() =>
      w.container.read(pluginActionsProvider).gate.lockedIds();

  group('the very first play of the app', () {
    test(
      'a list of a removed plugin waits for the rows, then is refused',
      () async {
        w = StartGuardWorld();
        await w.open();
        // Removed before anything read the plugin state: the play itself is the
        // first reader, and `unknown` would let it through.
        await w.install(startGuardInstall);
        await w.remove(startGuardInstall);
        final play0 = play(w.online);
        final intent = w.player.intent;
        expect(await play0, isFalse);
        expect(w.player.queueState.items, isEmpty);
        expect(w.player.intent, intent);
        expect(w.refusals, 1);
      },
    );

    test(
      'rows that arrive late are waited for, not read as "nothing known"',
      () async {
        final late = Completer<List<StreamingPluginRow>>();
        w = StartGuardWorld(
          more: [
            streamingPluginRowsProvider.overrideWith(
              (ref) => Stream.fromFuture(late.future),
            ),
          ],
        );
        await w.open();
        w.player;
        final started = play(w.online);
        await w.settle();
        late.complete([
          StreamingPluginRow(
            installId: startGuardInstall,
            name: 'Audius',
            origin: 'repo',
            installedAt: 1,
            removedAt: 5,
          ),
        ]);
        expect(await started, isFalse);
        expect(w.player.queueState.items, isEmpty);
      },
    );

    test('files never wait for the plugin state', () async {
      w = StartGuardWorld(
        more: [
          streamingPluginRowsProvider.overrideWith(
            (ref) => Stream<List<StreamingPluginRow>>.fromFuture(
              Completer<List<StreamingPluginRow>>().future,
            ),
          ),
        ],
      );
      await w.open();
      expect(await play(w.files), isTrue);
      expect(w.player.queueState.items, hasLength(3));
    });

    test(
      'the first ▶ on files, then a blocked list, keeps the queue',
      () async {
        w = StartGuardWorld();
        await w.open();
        await w.install(startGuardInstall);
        await w.remove(startGuardInstall);
        await play(w.files);
        final before = w.player.queueState.items;
        expect(await play(w.online), isFalse);
        expect(w.player.queueState.items, before);
      },
    );

    test('the player starts reading the state when it is built', () async {
      w = StartGuardWorld();
      await w.open();
      await w.load(removed: false);
      w.player;
      await w.settle();
      expect(
        w.container.read(remoteSourcesProvider),
        isNot(RemoteSources.unknown),
      );
    });

    test(
      'state that never arrives lets the play through after the wait',
      () async {
        w = StartGuardWorld(
          more: [
            streamingPluginRowsProvider.overrideWith(
              (ref) => Stream<List<StreamingPluginRow>>.fromFuture(
                Completer<List<StreamingPluginRow>>().future,
              ),
            ),
          ],
        );
        await w.open(wait: const Duration(milliseconds: 150));
        expect(await play(w.online), isTrue);
        expect(w.player.queueState.items, hasLength(3));
      },
    );

    test('rows that fail to load let the play through', () async {
      w = StartGuardWorld(
        more: [
          streamingPluginRowsProvider.overrideWith(
            (ref) => Stream<List<StreamingPluginRow>>.error(StateError('db')),
          ),
        ],
      );
      await w.open();
      expect(await play(w.online), isTrue);
    });

    test('a gate that fails lets the play through', () async {
      w = StartGuardWorld(
        more: [
          startLockedIdsProvider.overrideWithValue(
            () => Future<Set<String>>.error(StateError('gate')),
          ),
        ],
      );
      await w.open();
      await w.load(removed: true);
      expect(await play(w.online), isTrue);
    });

    test(
      'a gate that never answers lets the play through at the limit',
      () async {
        w = StartGuardWorld(
          more: [
            startLockedIdsProvider.overrideWithValue(
              () => Completer<Set<String>>().future,
            ),
          ],
        );
        await w.open(wait: const Duration(milliseconds: 100));
        await w.load(removed: true);
        expect(await play(w.online), isTrue);
      },
    );

    test(
      'a loaded state with no streaming plugin at all means removed',
      () async {
        w = StartGuardWorld();
        await w.open();
        w.player;
        expect(await play(w.online), isFalse);
        await w.settle();
        expect(
          (w.notices.single as TrackSkipped).reason,
          UnplayableReason.sourceRemoved,
        );
      },
    );
  });

  group('the state changes while the app runs', () {
    test('removed, reinstalled, removed again', () async {
      w = StartGuardWorld();
      await w.open();
      await w.load(removed: true);
      expect(await play(w.online), isFalse);

      await w.install(startGuardInstall);
      await w.settle();
      expect(await play(w.online), isTrue, reason: 'back from the repository');
      expect(w.player.queueState.items, hasLength(3));

      await w.remove(startGuardInstall);
      await w.settle();
      final queue = w.player.queueState.items;
      expect(await play(w.online), isFalse);
      expect(w.player.queueState.items, queue);
    });
  });

  group('the lock is the player\'s own gate', () {
    Future<void> installAll() async {
      await w.install(startGuardInstall);
      await w.install(startGuardSecondInstall);
      await w.install(startGuardThirdInstall);
      await w.settle();
    }

    final byInstall = <String, List<TrackId> Function(StartGuardWorld)>{
      startGuardInstall: (w) => w.online,
      startGuardSecondInstall: (w) => w.second,
      startGuardThirdInstall: (w) => w.third,
    };

    test(
      'a list of a plugin the gate locks is refused, the rest plays',
      () async {
        w = StartGuardWorld();
        await w.open();
        await installAll();
        final gateLocked = await locked();
        expect(gateLocked, contains(startGuardThirdInstall));
        expect(gateLocked, isNot(contains(startGuardInstall)));
        for (final entry in byInstall.entries) {
          final queue = w.player.queueState.items;
          final started = await play(entry.value(w));
          expect(started, !gateLocked.contains(entry.key), reason: entry.key);
          if (!started) {
            expect(w.player.queueState.items, queue, reason: 'queue kept');
          }
        }
        final refused = byInstall.keys.where(gateLocked.contains).length;
        expect(refused, isPositive);
        expect(
          w.notices.whereType<TrackSkipped>().where(
            (n) => n.reason == UnplayableReason.proLocked,
          ),
          hasLength(refused),
        );
      },
    );

    test(
      'the older plugin loses its folder: the next one plays, as the gate says',
      () async {
        w = StartGuardWorld();
        await w.open();
        await installAll();
        await w.settle();
        w.player; // starts reading the rows
        await w.settle();
        final ids = byInstall.keys.toList();
        Set<String> rowsLocked() => {
          for (final id in ids)
            if (w.container
                    .read(remoteSourcesProvider)
                    .stateOf(
                      RemoteTrackInfo(sourceId: 1, installId: id, locator: 'x'),
                    ) ==
                TrackSourceState.locked)
              id,
        };
        // Only the disk changes, as after a restored backup: no scan runs.
        await w.plugins.loseFolder(startGuardInstall);
        final staleRows = rowsLocked();
        // The gate's answer from a gate that reports to nobody, so the rows
        // are not corrected yet.
        final gateLocked = await StreamingGate(
          rows: w.container.read(pluginRowsProvider),
          files: w.container.read(pluginFilesProvider),
          unlocked: () => false,
          preferred: () => w.container.read(streamingSlotPreferenceProvider),
        ).lockedIds();
        await w.settle();
        expect(rowsLocked(), staleRows, reason: 'the rows are still stale');
        expect(gateLocked, contains(startGuardInstall));
        // A plugin the rows lock and the gate does not (for a limit of 1 or 2).
        final freed = staleRows.difference(gateLocked);
        expect(freed, isNotEmpty);

        // The guard follows the gate, not the stale rows.
        final id = freed.first;
        expect(await play(byInstall[id]!(w)), isTrue);
        expect(
          w.player.queueState.items.map((i) => i.trackId),
          byInstall[id]!(w),
        );
        // The guard's own look corrected the rows: they agree for every plugin.
        await w.settle();
        expect(rowsLocked(), gateLocked);
        // The plugin without a folder: the guard says what the gate says.
        expect(await play(w.online), !gateLocked.contains(startGuardInstall));
      },
    );

    test('with Pro nothing is locked', () async {
      w = StartGuardWorld();
      await w.open();
      await installAll();
      w.plugins.license.set(LicenseStatus.granted);
      await w.settle();
      expect(await locked(), isEmpty);
      expect(await play(w.third), isTrue);
    });
  });

  group('entry points that need no screen keep the running queue', () {
    late List<TrackInfo> infos;

    setUp(() => w = StartGuardWorld());

    Future<void> prepare() async {
      await w.open();
      await w.load(removed: true);
      infos = await loadTrackInfos(w.db, w.online);
      await w.container
          .read(playbackCommandsProvider)
          .playTracks(w.files, startIndex: 1, context: ctx);
      w.player;
      await w.settle();
    }

    final entries = <String, Future<Object?> Function(StartGuardWorld w)>{
      'a day of Lịch sử': (w) => w.container
          .read(historyActionsProvider)
          .playDay(
            HistoryDay(DateTime(2026, 12, 7), [
              for (final (i, t) in infos.indexed)
                HistoryPlay(
                  id: i,
                  uid: 'h$i',
                  track: t,
                  playedAt: 1,
                  listenedMs: 1,
                  ordinal: 1,
                ),
            ]),
          ),
      'a row of Lịch sử': (w) =>
          w.container.read(historyActionsProvider).playFrom(infos, infos[1]),
      'Phát nhiều nhất': (w) =>
          w.container.read(historyActionsProvider).playTop([
            for (final (i, t) in infos.indexed)
              TopEntry(rank: i + 1, track: t, count: 3, lastPlayedAt: 1),
          ]),
      'an AI card': (w) =>
          w.container.read(chatTrackActionsProvider).play(w.online.first),
    };

    for (final entry in entries.entries) {
      test(entry.key, () async {
        await prepare();
        final before = w.player.queueState;
        final refusals = w.refusals;
        await entry.value(w);
        await w.settle();
        expect(
          w.player.queueState.items.map((i) => i.trackId),
          w.files,
          reason: 'the running queue stays',
        );
        expect(w.player.queueState.current, before.current);
        expect(w.player.intent, PlayIntent.playing);
        expect(w.refusals, refusals + 1, reason: 'one notice says why');
      });
    }
  });
}
