import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart' show pumpEventQueue;
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/library/state/saved_queues/saved_queue_providers.dart';
import 'package:kanaru/src/library/ui/browse/play_actions.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/state/player_controller.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart'
    show PluginSource;

import '../../database/support/test_db.dart';
import '../../online/tracks/tracks_test_support.dart' show repoSource;
import '../../library/ui/saved_queues/support/fake_saved_queue_store.dart';
import '../../plugins/data/store_test_support.dart' show testInstallId;
import '../../plugins/state/remote_sources_support.dart';

/// The plugin whose songs are [StartGuardWorld.online].
final startGuardInstall = testInstallId(1);

/// A second plugin, installed after the first, with [StartGuardWorld.second].
final startGuardSecondInstall = testInstallId(2);

/// A third, with [StartGuardWorld.third]: locked in Free whatever the limit
/// is (one or two sources).
final startGuardThirdInstall = testInstallId(3);

/// The real player and the real providers around it, on real plugin rows and
/// real package folders (a [SourceWorld]): nothing here feeds the plugin
/// state by hand, so a test changes it the way the app does (install, remove,
/// lose a folder). [online] are three songs of plugin [startGuardInstall],
/// [second] two each of [startGuardSecondInstall] and [startGuardThirdInstall], [files] three local ones.
class StartGuardWorld {
  StartGuardWorld({this.more = const []});

  /// Overrides added to the container (they must not repeat the world's own).
  final List<Override> more;

  late final AppDatabase db;
  late final SourceWorld plugins;
  late final List<TrackId> online;
  late final List<TrackId> second;
  late final List<TrackId> third;
  late final List<TrackId> files;
  late final FakeSavedQueueStore queues;
  final notices = <PlaybackNotice>[];
  var _listening = false;

  ProviderContainer get container => plugins.container;

  Future<void> open({Duration wait = const Duration(seconds: 5)}) async {
    db = openTestDb();
    Future<List<TrackId>> songs(String install, String prefix, int n) async {
      final source = await addSource(
        db,
        kind: SourceKind.plugin,
        name: install,
        root: install,
      );
      return [
        for (var i = 0; i < n; i++)
          TrackId(
            await addTrack(
              db,
              source,
              locator: '$prefix$i',
              title: '$prefix $i',
              status: TrackStatus.remote,
            ),
          ),
      ];
    }

    online = await songs(startGuardInstall, 'Shape of You', 3);
    second = await songs(startGuardSecondInstall, 'Bad Guy', 2);
    third = await songs(startGuardThirdInstall, 'Levitating', 2);
    final local = await addSource(db, root: '/music');
    await addMount(db, local, root: '/music');
    files = [
      for (var i = 0; i < 3; i++)
        TrackId(await addTrack(db, local, locator: 't$i.mp3', title: 'T$i')),
    ];
    queues = FakeSavedQueueStore([
      savedQueue(
        'q',
        savedAt: 1,
        ids: [for (final id in online) id.value],
        remote: {for (final id in online) id.value},
      ),
    ]);
    plugins = SourceWorld(
      db: db,
      more: [
        startGuardWaitProvider.overrideWithValue(wait),
        savedQueueStoreProvider.overrideWithValue(queues),
        scopeIdsReaderProvider.overrideWithValue((_, _) async => online),
        ...more,
      ],
    );
  }

  /// The player; the first call also starts listening to its notices.
  PlayerController get player {
    final player = container.read(playerControllerProvider);
    if (!_listening) {
      _listening = true;
      player.notices.listen(notices.add);
    }
    return player;
  }

  /// Installs plugin [install] from the repository (again after a removal).
  Future<void> install(String install) async {
    // Each plugin comes from its own repository entry (they must differ).
    final source = install == startGuardSecondInstall
        ? secondRepoSource
        : install == startGuardThirdInstall
        ? const PluginSource.repo(
            'https://repo.example.com/plugins.json',
            'third',
          )
        : repoSource;
    await plugins.install(install, source: source);
  }

  Future<void> remove(String install) => plugins.remove(install);

  /// The first plugin is installed, and removed when [removed]; then the
  /// streams deliver.
  Future<void> load({required bool removed}) async {
    await install(startGuardInstall);
    if (removed) await remove(startGuardInstall);
    await settle();
  }

  Future<void> settle() => pumpEventQueue(times: 100);

  /// How many notices said that a list was refused.
  int get refusals => notices.whereType<TrackSkipped>().length;

  Future<void> close() => plugins.dispose();
}
