import 'dart:math';
import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/l10n/gen/app_localizations_en.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/library/data/saved_queues/saved_queue_reads.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_models.dart';
import 'package:kanaru/src/library/state/play/play_requests.dart';
import 'package:kanaru/src/library/ui/saved_queues/saved_queue_labels.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/data/tracks/online_track_writer.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/source_scripts.dart';
import 'package:kanaru/src/online/state/actions/online_fetch_play.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/playback/data/saved_queue_writer.dart';
import 'package:kanaru/src/playback/domain/replaced_queue.dart';
import 'package:kanaru/src/plugins/data/run/run_cancel.dart';
import 'package:kanaru/src/plugins/data/store/plugin_rows.dart';

import '../../database/support/test_db.dart';
import '../../playback/support/controller_harness.dart';
import '../../plugins/data/store_test_support.dart';
import '../../support/fake_playback_commands.dart';
import '../state/browse/browse_test_support.dart' show browseScripts, settle;
import '../state/detail/detail_support.dart';
import '../tracks/tracks_test_support.dart';

/// From the context a play started with to the line the saved queue shows:
/// the real [SavedQueueWriter] over a real database, then the real read and
/// [savedQueueSourceLine]. [ids] are the tracks of the queue that is lost.
Future<String?> _savedLine(
  AppDatabase db,
  List<TrackId> ids,
  PlayContext? context,
) async {
  await SavedQueueWriter(db)
      .save(ReplacedQueue(tracks: ids, userOrder: ids, context: context), 1000);
  final rows = await loadSavedQueues(db);
  return savedQueueSourceLine(
    AppLocalizationsEn(),
    rows.single.summary.savedQueue!,
  );
}

void main() {
  late AppDatabase db;
  late String installId;
  late FakePlaybackCommands commands;
  late PlayRequests requests;
  late OnlinePlayAction action;

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    final rows = PluginRows(db);
    installId = testInstallId();
    await installStreaming(rows);
    commands = FakePlaybackCommands();
    final c = ProviderContainer();
    addTearDown(c.dispose);
    requests = c.read(playRequestsProvider.notifier);
    action = OnlinePlayAction(
      writer: OnlineTrackWriter(db, rows, configOf(db, rows), storageOf(db)),
      requests: requests,
      commands: commands,
    );
  });

  final cards = [
    for (var i = 0; i < 3; i++)
      track('c$i', title: 'Blinding Lights $i', artist: 'The Weeknd'),
  ];

  /// The last play: its tracks are the queue that the next play loses.
  Future<String?> lineOfLastPlay() {
    final play = commands.calls.whereType<PlayTracksCall>().last;
    return _savedLine(db, play.tracks, play.context);
  }

  test('a play from a search list is saved as "From <plugin>"', () async {
    await action.playFrom(installId, 'YouTube', cards, 1);
    expect(await lineOfLastPlay(), 'From YouTube');
  });

  test(
    'a play on an album page is saved as "From album <title> · <plugin>"',
    () async {
      await action.playFrom(
        installId,
        'YouTube',
        cards,
        0,
        page: (kind: OnlineCardKind.album, title: 'After Hours'),
      );
      expect(await lineOfLastPlay(), 'From album After Hours · YouTube');
    },
  );

  test(
    'a play on an artist page is saved as "From artist <name> · <plugin>"',
    () async {
      await action.playFrom(
        installId,
        'YouTube',
        cards,
        2,
        page: (kind: OnlineCardKind.artist, title: 'The Weeknd'),
      );
      expect(await lineOfLastPlay(), 'From artist The Weeknd · YouTube');
    },
  );

  test('a playlist or artist page is saved with its kind, a blank name with '
      'the plugin only', () async {
    for (final (kind, title, line) in [
      (
        OnlineCardKind.playlist,
        'Chill Hits',
        'From playlist Chill Hits · YouTube',
      ),
      (OnlineCardKind.artist, 'The Weeknd', 'From artist The Weeknd · YouTube'),
      (OnlineCardKind.artist, '  ', 'From YouTube'),
    ]) {
      commands.calls.clear();
      await db.customStatement('DELETE FROM playlists');
      await action.playFrom(
        installId,
        'YouTube',
        cards,
        0,
        page: (kind: kind, title: title),
      );
      expect(await lineOfLastPlay(), line);
    }
  });

  test(
    'a local artist, album and playlist are shown without a plugin name',
    () {
      for (final (kind, line) in [
        ('artist', 'From artist The Weeknd'),
        ('album', 'From album After Hours'),
        ('playlist', 'From playlist Chill Hits'),
      ]) {
        final name = line.substring(line.indexOf(kind) + kind.length + 1);
        expect(
          savedQueueSourceLine(
            AppLocalizationsEn(),
            SavedQueueInfo(savedAt: 0, contextKind: kind, contextLabel: name),
          ),
          line,
        );
      }
    },
  );

  test(
    'playing an album card is saved as "From album <title> · <plugin>"',
    () async {
      final client = FakeDetailBrowse();
      final fetchPlay = OnlineFetchPlay(
        loader: OnlineCardLoader(client, (_) => SourceReady(browseScripts)),
        requests: requests,
        action: action,
        random: Random(1),
      );
      final result = fetchPlay.play(
        installId,
        'YouTube',
        OnlineCardKind.album,
        'alb-1',
        title: 'After Hours',
        cancel: RunCancel(),
      );
      await settle();
      client.details.single.answer(detailOk(tracks: ['a', 'b', 'c']));
      expect(await result, OnlinePlayResult.played);
      expect(await lineOfLastPlay(), 'From album After Hours · YouTube');
    },
  );

  test(
    'a play from the AI assistant is saved as "From AI assistant"',
    () async {
      final h = await Harness.create();
      addTearDown(h.close);
      await h.play();
      await h.settle();
      await h.c.playTracksForTool(
        h.tracks.sublist(0, 2),
        contextLabel: AppLocalizationsEn().aiChatPlayContextLabel,
      );
      await h.settle();
      final source = await addSource(db);
      final ids = [
        for (var i = 0; i < 2; i++)
          TrackId(await addTrack(db, source, locator: 'ai$i')),
      ];
      expect(await _savedLine(db, ids, h.c.context), 'From AI assistant');
    },
  );

  test('a real selection is saved as "From the selected songs"', () async {
    final source = await addSource(db);
    final ids = [
      for (var i = 0; i < 2; i++)
        TrackId(await addTrack(db, source, locator: 's$i')),
    ];
    // The selection panel labels the play with the song count.
    final l10n = lookupAppLocalizations(const Locale('en'));
    final context = PlayContext(
      PlayContextKind.selection,
      label: l10n.librarySongCount(ids.length),
    );
    expect(await _savedLine(db, ids, context), 'From the selected songs');
  });
}
