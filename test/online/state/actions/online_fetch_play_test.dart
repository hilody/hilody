import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/play/play_requests.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/actions/online_fetch_play.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';

import '../../../support/fake_playback_commands.dart';
import '../browse/browse_test_support.dart' show browseScripts, settle;
import '../detail/detail_support.dart';

/// Gives every card the next track id; keeps what it was asked to write.
class _Writer implements OnlineTrackWriter {
  final written = <List<String>>[];

  /// The write waits for this.
  Future<void>? held;

  @override
  Future<List<TrackId>> upsertCards(
    String installId,
    List<OnlineCard> cards,
  ) async {
    written.add([for (final c in cards) c.id]);
    await held;
    return [for (var i = 0; i < cards.length; i++) TrackId(100 + i)];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _install = 'id-demo';

void main() {
  late FakeDetailBrowse client;
  late FakePlaybackCommands commands;
  late _Writer writer;
  late ProviderContainer container;
  late PlayRequests requests;
  late OnlineFetchPlay fetchPlay;
  late SourceScripts scripts;

  setUp(() {
    client = FakeDetailBrowse();
    commands = FakePlaybackCommands();
    writer = _Writer();
    container = ProviderContainer();
    addTearDown(container.dispose);
    requests = container.read(playRequestsProvider.notifier);
    scripts = SourceReady(browseScripts);
    fetchPlay = OnlineFetchPlay(
      loader: OnlineCardLoader(client, (_) => scripts),
      requests: requests,
      action: OnlinePlayAction(
        writer: writer,
        requests: requests,
        commands: commands,
      ),
      random: Random(1),
    );
  });

  Future<OnlinePlayResult> press(
    OnlineCardKind kind, {
    String title = 'After Hours',
    bool shuffle = false,
    RunCancel? cancel,
  }) {
    final result = fetchPlay.play(
      _install,
      'Audius',
      kind,
      kind == OnlineCardKind.album ? 'alb-1' : 'art-1',
      title: title,
      cancel: cancel ?? RunCancel(),
      shuffle: shuffle,
    );
    return result;
  }

  List<PlayTracksCall> plays() =>
      commands.calls.whereType<PlayTracksCall>().toList();

  test('an album plays its tracks from the first one', () async {
    final result = press(OnlineCardKind.album);
    await settle();
    expect(client.details.single.role, 'album');
    client.details.single.answer(detailOk(tracks: ['a', 'b', 'c']));
    expect(await result, OnlinePlayResult.played);
    expect(writer.written.single, ['a', 'b', 'c']);
    expect(plays().single.startIndex, isNull);
    expect(plays().single.shuffle, isFalse);
    // The queue is named after the album, and no library key is claimed.
    expect(plays().single.context.kind, PlayContextKind.album);
    expect(plays().single.context.label, 'After Hours · Audius');
    expect(plays().single.context.ref, isNull);
  });

  test('an artist play is named after the artist', () async {
    final result = press(OnlineCardKind.artist, title: 'The Weeknd');
    await settle();
    client.details.single.answer(detailOk(tracks: ['a']));
    await result;
    expect(plays().single.context.kind, PlayContextKind.artist);
    expect(plays().single.context.label, 'The Weeknd · Audius');
    expect(plays().single.context.ref, isNull);
  });

  test('a blank card title is a queue named after the plugin', () async {
    final result = press(OnlineCardKind.album, title: '  ');
    await settle();
    client.details.single.answer(detailOk(tracks: ['a']));
    await result;
    expect(plays().single.context.kind, PlayContextKind.queue);
    expect(plays().single.context.label, 'Audius');
  });

  test('an artist plays tracks, then the track cards of its lists', () async {
    final result = press(OnlineCardKind.artist);
    await settle();
    client.details.single.answer(
      detailOk(
        tracks: ['a'],
        sections: [
          listSection([song('b'), albumCard('x'), song('a')]),
          PageSection(layout: SectionLayout.shelf, cards: [song('shelf-only')]),
        ],
      ),
    );
    expect(await result, OnlinePlayResult.played);
    expect(writer.written.single, ['a', 'b']);
  });

  test('shuffle starts from a random track and sets the flag', () async {
    final result = press(OnlineCardKind.album, shuffle: true);
    await settle();
    client.details.single.answer(
      detailOk(tracks: [for (var i = 0; i < 20; i++) 't$i']),
    );
    await result;
    expect(plays().single.shuffle, isTrue);
    expect(plays().single.startIndex, Random(1).nextInt(20));
  });

  test('a fetch that completes after a newer play plays nothing', () async {
    final result = press(OnlineCardKind.album);
    await settle();
    // Something else took the player while the plugin was answering.
    requests.begin();
    client.details.single.answer(detailOk(tracks: ['a']));
    expect(await result, OnlinePlayResult.superseded);
    expect(plays(), isEmpty);
    expect(writer.written, isEmpty);
  });

  test('a fetch cancelled with its page plays nothing', () async {
    final cancel = RunCancel();
    final result = press(OnlineCardKind.album, cancel: cancel);
    await settle();
    cancel.cancel();
    expect(await result, OnlinePlayResult.superseded);
    expect(plays(), isEmpty);
    expect(writer.written, isEmpty);
  });

  test('a page closed while the rows are written plays nothing', () async {
    final write = Completer<void>();
    writer.held = write.future;
    final cancel = RunCancel();
    final result = press(OnlineCardKind.album, cancel: cancel);
    await settle();
    client.details.single.answer(detailOk(tracks: ['a']));
    await settle();
    expect(writer.written, hasLength(1));
    cancel.cancel();
    write.complete();
    expect(await result, OnlinePlayResult.superseded);
    expect(plays(), isEmpty);
  });

  test(
    'a failed fetch and an empty answer are failures, nothing written',
    () async {
      final failed = press(OnlineCardKind.album);
      await settle();
      client.details.last.answer(
        const OnlineFailed(OnlineFailure(OnlineFailureKind.server)),
      );
      expect(await failed, OnlinePlayResult.failed);

      final empty = press(OnlineCardKind.artist);
      await settle();
      client.details.last.answer(detailOk());
      expect(await empty, OnlinePlayResult.failed);
      expect(plays(), isEmpty);
      expect(writer.written, isEmpty);
    },
  );

  test('scripts that are not ready run nothing and fail', () async {
    scripts = const SourceScriptsLoading();
    expect(await press(OnlineCardKind.album), OnlinePlayResult.failed);
    expect(client.details, isEmpty);
  });

  test('a card kind with no page fails without a run', () async {
    final result = fetchPlay.play(
      _install,
      'Audius',
      OnlineCardKind.track,
      't-1',
      title: 'Blinding Lights',
      cancel: RunCancel(),
    );
    expect(await result, OnlinePlayResult.failed);
    expect(client.details, isEmpty);
  });

  test('a playlist card runs the playlist script once and plays it', () async {
    final result = fetchPlay.play(
      _install,
      'Audius',
      OnlineCardKind.playlist,
      'pl-1',
      title: 'Today\'s Top Hits',
      cancel: RunCancel(),
    );
    await settle();
    final run = client.details.single;
    expect(run.role, 'playlist');
    expect(run.id, 'pl-1');
    run.answer(detailOk(tracks: ['a', 'b']));
    expect(await result, OnlinePlayResult.played);
    expect(plays(), isNotEmpty);
  });

  test('a card menu play takes its number when pressed', () async {
    final before = container.read(playRequestsProvider);
    final result = press(OnlineCardKind.album);
    // Before the plugin answers: any older pending request is already stale.
    expect(container.read(playRequestsProvider), before + 1);
    await settle();
    client.details.single.answer(detailOk(tracks: ['a']));
    await result;
  });
}
