import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/library/state/play/play_requests.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/results/search_hit.dart';
import 'package:hilody/src/online/state/results/play_hits.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../database/support/test_db.dart';
import '../../plugins/data/store_test_support.dart';
import '../../support/fake_playback_commands.dart';
import '../tracks/tracks_test_support.dart';

const _context = PlayContext(PlayContextKind.queue, label: 'Search');

void main() {
  late AppDatabase db;
  late FakePlaybackCommands commands;
  late PlayHitsAction action;
  // Cloud writes: the account and songs of each, and the accounts that fail.
  late List<String> ensured;
  late Set<String> broken;
  final a = testInstallId();
  final b = testInstallId(2);

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    final rows = PluginRows(db);
    await installStreaming(rows, installId: a);
    // One repository entry is one plugin: b is another entry.
    await installStreaming(
      rows,
      installId: b,
      source: const PluginSource.repo(
        'https://repo.example.com/plugins.json',
        'other',
      ),
    );
    commands = FakePlaybackCommands();
    final c = ProviderContainer();
    addTearDown(c.dispose);
    action = PlayHitsAction(
      writer: OnlineTrackWriter(db, rows, configOf(db, rows), storageOf(db)),
      requests: c.read(playRequestsProvider.notifier),
      commands: commands,
      ensureCloud: (uid, items, {priorityIndex}) async {
        if (broken.contains(uid)) throw StateError('account');
        ensured.add(
          '$uid:${items.map((i) => i.locator).join(',')}@$priorityIndex',
        );
        return [
          for (final item in items) TrackId(8000 + int.parse(item.locator)),
        ];
      },
    );
    ensured = [];
    broken = {};
  });

  List<PlayTracksCall> plays() => commands.calls.cast<PlayTracksCall>();

  const library = LibrarySongHit(TrackId(9000));
  SourceCardHit card(String install, String id) =>
      SourceCardHit(install, track(id));

  test('the queue is every shown song in order, from the tapped one', () async {
    Map<HitKey, TrackId>? marks;
    final result = await action.play(
      [library, card(a, 'x'), card(b, 'x'), null, card(a, 'y')],
      tapped: card(b, 'x'),
      context: _context,
      onPlayed: (ids) => marks = ids,
    );
    expect(result, OnlinePlayResult.played);
    final play = plays().single;
    final ax = marks![card(a, 'x').key]!;
    final bx = marks![card(b, 'x').key]!;
    // The same card id in two sources is two tracks.
    expect(ax, isNot(bx));
    expect(play.tracks, [library.id, ax, bx, marks![card(a, 'y').key]]);
    expect(play.startIndex, 2);
  });

  test('a source that cannot be written is left out', () async {
    final result = await action.play(
      [card('gone', '1'), library, card(a, 'x')],
      tapped: card(a, 'x'),
      context: _context,
    );
    expect(result, OnlinePlayResult.played);
    expect(plays().single.tracks, hasLength(2));
    expect(plays().single.startIndex, 1);
  });

  test('unless it holds the tapped song: then nothing plays', () async {
    final result = await action.play(
      [library, card('gone', '1')],
      tapped: card('gone', '1'),
      context: _context,
    );
    expect(result, OnlinePlayResult.refused);
    expect(plays(), isEmpty);
  });

  test('with nothing tapped, a broken first source is only left out', () async {
    final result = await action.play([
      card('gone', '1'),
      card(a, 'x'),
    ], context: _context);
    expect(result, OnlinePlayResult.played);
    expect(plays().single.tracks, hasLength(1));
    expect(plays().single.startIndex, isNull);
  });

  test('when no source can be written it says so', () async {
    final result = await action.play([
      card('gone', '1'),
      card('gone too', '1'),
    ], context: _context);
    expect(result, OnlinePlayResult.refused);
    expect(plays(), isEmpty);
  });

  test('a refused tapped source writes no other source', () async {
    await action.play(
      [card(a, 'x'), card('gone', '1')],
      tapped: card('gone', '1'),
      context: _context,
    );
    final rows = await db.customSelect('SELECT id FROM tracks').get();
    expect(rows, isEmpty);
  });

  test('a list the player refuses leaves no mark', () async {
    commands.playAccepted = false;
    var marked = false;
    final result = await action.play(
      [library, card(a, 'x')],
      context: _context,
      onPlayed: (_) => marked = true,
    );
    expect(result, OnlinePlayResult.declined);
    expect(marked, isFalse);
  });

  test('at most 200 songs around the tapped one', () async {
    final songs = [for (var i = 0; i < 250; i++) LibrarySongHit(TrackId(i))];
    await action.play(songs, tapped: songs[220], context: _context);
    final play = plays().single;
    expect(play.tracks, hasLength(200));
    expect(play.tracks[play.startIndex!], const TrackId(220));
  });

  CloudSongHit cloud(String uid, String locator) => CloudSongHit(
    uid,
    CloudSongItem(accountUid: uid, locator: locator, relPath: locator),
  );

  test(
    'cloud songs are written once per account and keep their places',
    () async {
      Map<HitKey, TrackId>? marks;
      final result = await action.play(
        [cloud('c', '1'), library, cloud('d', '2'), cloud('c', '3')],
        tapped: cloud('c', '3'),
        context: _context,
        onPlayed: (ids) => marks = ids,
      );
      expect(result, OnlinePlayResult.played);
      expect(ensured, ['c:1,3@1', 'd:2@null']);
      expect(plays().single.tracks, const [
        TrackId(8001),
        TrackId(9000),
        TrackId(8002),
        TrackId(8003),
      ]);
      expect(plays().single.startIndex, 3);
      expect(marks![cloud('d', '2').key], const TrackId(8002));
    },
  );

  test(
    'a broken account is left out, unless it holds the tapped song',
    () async {
      broken = {'c'};
      final rows = [cloud('c', '1'), library, cloud('d', '2')];
      expect(
        await action.play(rows, tapped: rows[2], context: _context),
        OnlinePlayResult.played,
      );
      expect(plays().single.tracks, const [TrackId(9000), TrackId(8002)]);
      expect(plays().single.startIndex, 1);

      ensured = [];
      commands.calls.clear();
      expect(
        await action.play(rows, tapped: rows[0], context: _context),
        OnlinePlayResult.failed,
      );
      expect(plays(), isEmpty);
      expect(ensured, isEmpty);
    },
  );

  test('the newest tap wins', () async {
    final rows = [card(a, 'x'), card(a, 'y')];
    final first = action.play(rows, tapped: rows[0], context: _context);
    final second = action.play(rows, tapped: rows[1], context: _context);
    expect(await first, OnlinePlayResult.superseded);
    expect(await second, OnlinePlayResult.played);
    expect(plays(), hasLength(1));
  });
}
