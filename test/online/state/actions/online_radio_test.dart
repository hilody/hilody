import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/library/state/play/play_requests.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/run/ai_run_options.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/actions/online_radio.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';

import '../../../support/fake_playback_commands.dart';
import '../browse/browse_test_support.dart'
    show FakeCall, browseScripts, settle;
import '../detail/detail_support.dart' show FakeDetailBrowse, albumCard, song;

class _Writer implements OnlineTrackWriter {
  /// The write waits for this.
  Future<void>? held;

  final written = <List<String>>[];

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

/// `related` waits for the test; a bad id throws before any run, like the
/// real client.
class _Client extends FakeDetailBrowse {
  final related_ = <FakeCall<PageRead>>[];
  bool throwSync = false;

  @override
  Future<OnlineResult<PageRead>> related(
    DeclaredScripts scripts,
    String trackId, {
    String? next,
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) {
    if (throwSync) throw ArgumentError('bad id');
    final c = FakeCall<PageRead>('related', cancel);
    related_.add(c);
    return c.future;
  }
}

OnlineResult<PageRead> relatedOk(List<OnlineCard> cards) => OnlineOk(
  PageRead(
    OnlinePage(
      sections: [PageSection(layout: SectionLayout.list, cards: cards)],
    ),
  ),
);

void main() {
  late _Client client;
  late FakePlaybackCommands commands;
  late _Writer writer;
  late PlayRequests requests;
  late OnlineRadio radio;

  setUp(() {
    client = _Client();
    commands = FakePlaybackCommands();
    writer = _Writer();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    requests = container.read(playRequestsProvider.notifier);
    radio = OnlineRadio(
      client: client,
      requests: requests,
      action: OnlinePlayAction(
        writer: writer,
        requests: requests,
        commands: commands,
      ),
    );
  });

  Future<OnlinePlayResult> press([OnlineCard? seed]) => radio.start(
    'i',
    browseScripts,
    seed ?? song('seed'),
    'Audius',
    cancel: RunCancel(),
  );

  List<PlayTracksCall> plays() =>
      commands.calls.whereType<PlayTracksCall>().toList();

  test('cancelled while its rows are written plays nothing', () async {
    final write = Completer<void>();
    writer.held = write.future;
    final cancel = RunCancel();
    final result = radio.start(
      'i',
      browseScripts,
      song('seed'),
      'Audius',
      cancel: cancel,
    );
    await settle();
    client.related_.single.answer(relatedOk([song('a')]));
    await settle();
    expect(writer.written, hasLength(1));
    cancel.cancel();
    write.complete();
    expect(await result, OnlinePlayResult.superseded);
    expect(plays(), isEmpty);
  });

  test(
    'queue is the seed first, then related tracks without repeats',
    () async {
      final result = press();
      await settle();
      client.related_.single.answer(
        relatedOk([
          song('a'),
          song('seed'),
          song('b'),
          song('a'),
          albumCard('x'),
        ]),
      );
      expect(await result, OnlinePlayResult.played);
      expect(writer.written.single, ['seed', 'a', 'b']);
      expect(plays().single.startIndex, isNull);
      // A radio is the plugin's, whatever page it started on.
      expect(plays().single.context.kind, PlayContextKind.queue);
      expect(plays().single.context.label, 'Audius');
    },
  );

  test('the queue holds at most 200 songs, the seed included', () {
    final page = OnlinePage(
      sections: [
        PageSection(
          layout: SectionLayout.list,
          cards: [for (var i = 0; i < 300; i++) song('t$i')],
        ),
      ],
    );
    final queue = radioQueue(song('seed'), page);
    expect(queue, hasLength(maxRadioCards));
    expect(queue.first.id, 'seed');
  });

  test('a second press for the same seed while one runs is ignored', () async {
    final first = press();
    await settle();
    expect(await press(), OnlinePlayResult.superseded);
    expect(client.related_, hasLength(1));
    client.related_.single.answer(relatedOk([song('a')]));
    expect(await first, OnlinePlayResult.played);
    // Once done, the same seed may start again.
    final again = press();
    await settle();
    expect(client.related_, hasLength(2));
    client.related_.last.answer(relatedOk([song('a')]));
    await again;
  });

  test('a synchronous ArgumentError from related is a failure', () async {
    client.throwSync = true;
    expect(await press(), OnlinePlayResult.failed);
    expect(plays(), isEmpty);
  });

  test('a failed or empty answer is a failure and plays nothing', () async {
    var result = press();
    await settle();
    client.related_.last.answer(
      const OnlineFailed(OnlineFailure(OnlineFailureKind.server)),
    );
    expect(await result, OnlinePlayResult.failed);
    result = press();
    await settle();
    client.related_.last.answer(relatedOk([]));
    expect(await result, OnlinePlayResult.failed);
    expect(plays(), isEmpty);
  });

  test('an answer after a newer play plays nothing', () async {
    final result = press();
    await settle();
    requests.begin();
    client.related_.single.answer(relatedOk([song('a')]));
    expect(await result, OnlinePlayResult.superseded);
    expect(plays(), isEmpty);
    expect(writer.written, isEmpty);
  });

  test('a cancelled run is superseded, not a failure', () async {
    final cancel = RunCancel();
    final result = radio.start(
      'i',
      browseScripts,
      song('seed'),
      'Audius',
      cancel: cancel,
    );
    await settle();
    cancel.cancel();
    expect(await result, OnlinePlayResult.superseded);
  });
}
