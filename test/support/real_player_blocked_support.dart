import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/playback_commands.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/player_controller.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody/src/plugins/state/streaming_slot_preference.dart';

import '../database/support/test_db.dart';
import '../playback/support/controller_harness.dart' show ctx;
import 'async_settle.dart';
import 'fake_playback_commands.dart';

/// The plugin install every online test song belongs to.
const blockedInstall = 'inst-1';

/// Online songs of a plugin that is not there any more, plus the files a
/// queue is already playing: what a screen test needs to press a play button
/// on a list that cannot play, with the real player behind it.
class BlockedWorld {
  BlockedWorld._(this.online, this.files);

  /// Songs of the removed plugin, ids in play order.
  final List<TrackId> online;

  /// Local songs the running queue is made of.
  final List<TrackId> files;

  /// Adds the plugin source with [onlineCount] online songs, then a local
  /// source with [fileCount] files. The online songs come first, so their
  /// ids are 1..[onlineCount] in a fresh database that holds no other track.
  static Future<BlockedWorld> seed(
    AppDatabase db, {
    int onlineCount = 3,
    int fileCount = 3,
  }) async {
    final plugin = await addSource(
      db,
      kind: SourceKind.plugin,
      name: 'Audius',
      root: blockedInstall,
    );
    final online = [
      for (var i = 0; i < onlineCount; i++)
        TrackId(
          await addTrack(
            db,
            plugin,
            locator: 'r$i',
            title: 'Online $i',
            status: TrackStatus.remote,
          ),
        ),
    ];
    final local = await addSource(db, name: 'Files', root: '/blocked-music');
    await addMount(db, local, root: '/blocked-music');
    final files = [
      for (var i = 0; i < fileCount; i++)
        TrackId(
          await addTrack(db, local, locator: 'f$i.mp3', title: 'File $i'),
        ),
    ];
    return BlockedWorld._(online, files);
  }
}

/// Overrides that make the plugin of [BlockedWorld.online] removed for the
/// real player of the container.
List<Override> removedPluginOverrides() => [
  streamingPluginRowsProvider.overrideWith(
    (ref) => Stream.value([
      StreamingPluginRow(
        installId: blockedInstall,
        name: 'Audius',
        origin: 'repo',
        installedAt: 1,
        removedAt: 5,
      ),
    ]),
  ),
  pluginActivityProvider.overrideWith(
    (ref) => Stream.value(const PluginActivitySnapshot()),
  ),
  // The gate's answer without the plugin services: nothing else is locked.
  startLockedIdsProvider.overrideWithValue(() async => <String>{}),
  pluginStreamingUnlockedProvider.overrideWithValue(false),
  streamingSlotPreferenceProvider.overrideWithValue(const <String>[]),
];

/// What a screen rig takes as its play commands (they expect a fake) while the
/// plays reach the real player: [bind] it to the rig's container after the
/// rig is pumped. A rig cannot override the commands twice.
class RealPlayerCommands extends FakePlaybackCommands {
  ProviderContainer? _container;

  void bind(ProviderContainer container) => _container = container;

  PlaybackCommands get _player => _container!.read(playerControllerProvider);

  @override
  Future<bool> playTracks(
    List<TrackId> tracks, {
    int? startIndex,
    bool shuffle = false,
    required PlayContext context,
  }) => _player.playTracks(
    tracks,
    startIndex: startIndex,
    shuffle: shuffle,
    context: context,
  );

  @override
  Future<void> playNext(List<TrackId> tracks) => _player.playNext(tracks);

  @override
  Future<void> enqueue(List<TrackId> tracks) => _player.enqueue(tracks);

  @override
  Future<bool> appendTo(PlayContext owner, List<TrackId> tracks) =>
      _player.appendTo(owner, tracks);
}

/// A queue of files that is playing, read back later to prove a refused play
/// left it alone.
class RunningQueue {
  RunningQueue._(this.player, this.files, this.current);

  final PlayerController player;
  final List<TrackId> files;
  final int? current;
  final List<PlaybackNotice> notices = [];

  /// Starts [files] at the second song on the real player of [container].
  static Future<RunningQueue> start(
    WidgetTester tester,
    ProviderContainer container,
    List<TrackId> files,
  ) async {
    // Built and used in the real zone: its database reads must not wait for
    // the test's fake clock.
    final (player, started) = (await tester.runAsync(() async {
      final player = container.read(playerControllerProvider);
      final ok = await player.playTracks(files, startIndex: 1, context: ctx);
      await player.settled();
      return (player, ok);
    }))!;
    expect(started, isTrue, reason: 'the files play');
    final queue = RunningQueue._(player, files, player.queueState.current);
    player.notices.listen(queue.notices.add);
    return queue;
  }

  /// Lets the real database, the play chain and the pending frames finish.
  Future<void> settle(WidgetTester tester) async {
    await settleIo(tester, rounds: 8, step: const Duration(milliseconds: 100));
    await tester.runAsync(player.settled);
    await tester.pump();
  }

  /// The queue, its place and the play state are as they were, and the
  /// player said once why it refused.
  void expectKept() {
    expect(
      player.queueState.items.map((i) => i.trackId).toList(),
      files,
      reason: 'the running queue stays',
    );
    expect(player.queueState.current, current);
    expect(player.intent, PlayIntent.playing);
    expect(notices.whereType<TrackSkipped>(), hasLength(1));
  }
}
