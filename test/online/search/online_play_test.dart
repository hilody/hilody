import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/ui/saved_queues/saved_queue_labels.dart';
import 'package:hilody/src/library/ui/browse/play_actions.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/playback/domain/playback_commands.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';

import '../../database/support/test_db.dart';
import '../../plugins/data/store_test_support.dart';
import '../tracks/tracks_test_support.dart';
import 'search_test_support.dart' show captureLogs, flat;

class _Play {
  _Play(this.ids, this.startIndex, this.context);

  final List<TrackId> ids;
  final int? startIndex;
  final PlayContext context;
}

// reuse-ok: test-fake: scenario double: call times by Stopwatch, failWith thrown before recording
class _FakeCommands implements PlaybackCommands {
  final plays = <_Play>[];
  final times = <int>[];
  var starts = true;
  Object? failWith;
  final clock = Stopwatch()..start();

  @override
  Future<bool> playTracks(
    List<TrackId> tracks, {
    int? startIndex,
    bool shuffle = false,
    required PlayContext context,
  }) async {
    times.add(clock.elapsedMicroseconds);
    if (failWith != null) throw failWith!;
    plays.add(_Play(tracks, startIndex, context));
    return starts;
  }

  @override
  Future<void> playNext(List<TrackId> tracks) async {}

  @override
  Future<void> enqueue(List<TrackId> tracks) async {}

  @override
  Future<bool> appendTo(PlayContext owner, List<TrackId> tracks) async => true;
}

List<OnlineCard> songs(int n) => [
  for (var i = 0; i < n; i++)
    track(
      'c$i',
      title: 'Blinding Lights $i',
      artist: 'The Weeknd',
      duration: const Duration(minutes: 3),
      artworkUrl: 'https://cdn.example.com/c/$i.jpg',
    ),
];

void main() {
  late AppDatabase db;
  late String installId;
  late _FakeCommands commands;
  late PlayRequests requests;
  late OnlinePlayAction action;

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    final rows = PluginRows(db);
    installId = testInstallId();
    await installStreaming(rows);
    commands = _FakeCommands();
    final c = ProviderContainer();
    addTearDown(c.dispose);
    requests = c.read(playRequestsProvider.notifier);
    action = OnlinePlayAction(
      writer: OnlineTrackWriter(db, rows, configOf(db, rows), storageOf(db)),
      requests: requests,
      commands: commands,
    );
  });

  test(
    'plays the window around the tapped row, labelled by the source',
    () async {
      final cards = songs(300);
      Map<String, TrackId>? written;
      final r = await action.playFrom(
        installId,
        'Audius',
        cards,
        250,
        onUpserted: (m) => written = m,
      );
      expect(r, OnlinePlayResult.played);
      final play = commands.plays.single;
      expect(play.ids.length, 200);
      expect(play.startIndex, 150);
      expect(play.ids[play.startIndex!], written!['c250']);
      expect(play.context.label, 'Audius');
      expect(written!.length, 200);
      expect(written!.containsKey('c99'), isFalse);
      expect(written!.containsKey('c100'), isTrue);
    },
  );

  test('a play from a source list is saved as "From <plugin>"', () async {
    await action.playFrom(installId, 'YouTube', songs(5), 1);
    final context = commands.plays.single.context;
    // The saved queue stores kind name, ref and label as plain strings.
    final info = SavedQueueInfo(
      savedAt: 0,
      contextKind: context.kind.name,
      contextRef: context.ref,
      contextLabel: context.label,
    );
    expect(savedQueueSourceLine(AppLocalizationsEn(), info), 'From YouTube');
    expect(savedQueueSourceLine(AppLocalizationsVi(), info), 'Từ YouTube');
    expect(context.ref, isNull);
  });

  test('the newest tap wins', () async {
    final cards = songs(10);
    final first = action.playFrom(installId, 'Audius', cards, 2);
    final second = action.playFrom(installId, 'Audius', cards, 7);
    expect(await first, OnlinePlayResult.superseded);
    expect(await second, OnlinePlayResult.played);
    expect(commands.plays.length, 1);
    expect(commands.plays.single.startIndex, 7);
  });

  test('a superseded tap does not report its rows as played', () async {
    final cards = songs(10);
    var firstReported = false;
    final first = action.playFrom(
      installId,
      'Audius',
      cards,
      2,
      onUpserted: (_) => firstReported = true,
    );
    Map<String, TrackId>? second;
    final next = action.playFrom(
      installId,
      'Audius',
      cards,
      7,
      onUpserted: (m) => second = m,
    );
    expect(await first, OnlinePlayResult.superseded);
    await next;
    expect(firstReported, isFalse);
    expect(second, isNotNull);
  });

  test('a tap in the library supersedes an online one', () async {
    final pending = action.playFrom(installId, 'Audius', songs(5), 1);
    requests.begin();
    expect(await pending, OnlinePlayResult.superseded);
    expect(commands.plays, isEmpty);
  });

  test(
    'a plugin that cannot be written for is refused, nothing plays',
    () async {
      final r = await action.playFrom(fileId('gone'), 'Audius', songs(3), 0);
      expect(r, OnlinePlayResult.refused);
      expect(commands.plays, isEmpty);
    },
  );

  test('a player that keeps its queue is told apart from a play', () async {
    commands.starts = false;
    var reported = false;
    final r = await action.playFrom(
      installId,
      'Audius',
      songs(3),
      0,
      onUpserted: (_) => reported = true,
    );
    expect(r, OnlinePlayResult.declined);
    expect(reported, isFalse, reason: 'the old queue keeps its mark');
  });

  test('a player error or a bad index is a failure, not a throw', () async {
    commands.failWith = StateError('queue broke');
    expect(
      await action.playFrom(installId, 'Audius', songs(3), 1),
      OnlinePlayResult.failed,
    );
    commands.failWith = null;
    expect(
      await action.playFrom(installId, 'Audius', songs(3), 9),
      OnlinePlayResult.failed,
    );
    expect(
      await action.playFrom(installId, 'Audius', const [], 0),
      OnlinePlayResult.failed,
    );
  });

  test('logs hold no title and no link', () async {
    final logs = captureLogs();
    commands.failWith = StateError('Shape of You');
    await action.playFrom(installId, 'Audius', songs(3), 1);
    await action.playFrom(fileId('gone'), 'Audius', songs(3), 1);
    expect(logs, isNotEmpty);
    final text = flat(logs);
    expect(text, isNot(contains('Blinding')));
    expect(text, isNot(contains('cdn.example')));
    expect(text, isNot(contains('Shape of You')));
  });

  for (final n in [20, 200]) {
    test('time to playTracks for $n cards', () async {
      final cards = songs(n);
      // First call opens the database and warms statements outside the timing.
      await action.playFrom(installId, 'Audius', songs(1), 0);
      final runs = <int>[];
      for (var i = 0; i < 3; i++) {
        commands.times.clear();
        final start = commands.clock.elapsedMicroseconds;
        await action.playFrom(installId, 'Audius', [
          for (final c in cards) track('r$i-${c.id}', title: c.title),
        ], n ~/ 2);
        runs.add((commands.times.single - start) ~/ 1000);
      }
      runs.sort();
      // ignore: avoid_print
      print('playFrom $n cards -> playTracks (in-memory db): ${runs[1]} ms');
      expect(runs[1], lessThan(2000));
    });
  }
}
