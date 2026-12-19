import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/paging/card_page_merge.dart'
    show maxPagedPages;
import 'package:hilody/src/online/state/actions/save_all_loader.dart';

import '../browse/browse_test_support.dart' show browseScripts, settle;
import '../detail/detail_support.dart';

void main() {
  late FakeDetailBrowse client;
  var current = true;

  setUp(() {
    client = FakeDetailBrowse();
    current = true;
  });

  SaveAllLoader loader({
    List<String> held = const ['a'],
    String? next = 'p2',
    Set<String> seen = const {},
    int pages = 1,
  }) {
    final l = SaveAllLoader(
      client: client,
      scripts: browseScripts,
      key: albumKey,
      cards: [for (final id in held) song(id)],
      next: next,
      seenNext: seen,
      pages: pages,
      isCurrent: () => current,
    );
    addTearDown(l.dispose);
    return l;
  }

  List<String> ids(SaveLoad s) => [for (final c in (s as SaveDone).cards) c.id];

  test('three pages are merged into one list', () async {
    final l = loader();
    final done = l.start();
    await settle();
    expect(client.details.single.next, 'p2');
    client.details.last.answer(detailOk(tracks: ['b', 'c'], next: 'p3'));
    await settle();
    expect((l.state.value as SaveLoading).count, 3);
    client.details.last.answer(detailOk(tracks: ['d']));
    await done;
    expect(ids(l.state.value), ['a', 'b', 'c', 'd']);
    expect((l.state.value as SaveDone).stoppedEarly, isFalse);
  });

  test('a snapshot with no next is done at once', () async {
    final l = loader(next: null);
    await l.start();
    expect(ids(l.state.value), ['a']);
    expect(client.calls, isEmpty);
  });

  test('cards past the cap are cut to 1000', () async {
    final l = loader();
    final done = l.start();
    await settle();
    client.details.last.answer(
      detailOk(tracks: [for (var i = 0; i < 1200; i++) 't$i'], next: 'p3'),
    );
    await done;
    expect((l.state.value as SaveDone).cards, hasLength(1000));
    expect(client.details, hasLength(1), reason: 'paging stopped at the cap');
  });

  test('a repeated token stops paging and marks stoppedEarly', () async {
    final l = loader(seen: {'p2'});
    final done = l.start();
    await settle();
    client.details.last.answer(detailOk(tracks: ['b'], next: 'p2'));
    await done;
    expect(ids(l.state.value), ['a', 'b']);
    expect((l.state.value as SaveDone).stoppedEarly, isTrue);
  });

  test('hitting maxPagedPages stops paging and marks stoppedEarly', () async {
    final l = loader(pages: maxPagedPages - 1);
    final done = l.start();
    await settle();
    client.details.last.answer(detailOk(tracks: ['b'], next: 'p51'));
    await done;
    expect(ids(l.state.value), ['a', 'b']);
    expect((l.state.value as SaveDone).stoppedEarly, isTrue);
    expect((l.state.value as SaveDone).truncated, isFalse);
  });

  test('cancel mid-page ends the run and publishes no result', () async {
    final l = loader();
    final done = l.start();
    await settle();
    l.cancel();
    await done;
    expect(l.cancelled, isTrue);
    expect(l.state.value, isA<SaveCancelled>());
    expect(client.details.single.cancel.isCancelled, isTrue);
  });

  test('cancel after the last page leaves the loader cancelled', () async {
    final l = loader();
    final done = l.start();
    await settle();
    client.details.last.answer(detailOk(tracks: ['b']));
    await done;
    expect(l.state.value, isA<SaveDone>());
    l.cancel();
    expect(l.cancelled, isTrue);
    expect(l.state.value, isA<SaveCancelled>());
  });

  test('a plugin that changes while a page loads fails the save', () async {
    final l = loader();
    final done = l.start();
    await settle();
    current = false;
    client.details.last.answer(detailOk(tracks: ['b'], next: 'p3'));
    await done;
    final s = l.state.value as SaveFailed;
    expect(s.failure.kind, OnlineFailureKind.pluginMissing);
    expect(client.details, hasLength(1));
  });

  test('markGone cancels the run and fails', () async {
    final l = loader();
    final done = l.start();
    await settle();
    l.markGone();
    await done;
    expect(client.details.single.cancel.isCancelled, isTrue);
    expect(l.state.value, isA<SaveFailed>());
  });

  test('a failed page stops with its failure, retry starts from the '
      'snapshot', () async {
    final l = loader();
    var done = l.start();
    await settle();
    client.details.last.answer(detailOk(tracks: ['b'], next: 'p3'));
    await settle();
    client.details.last.answer(
      const OnlineFailed(OnlineFailure(OnlineFailureKind.rateLimited)),
    );
    await done;
    final failed = l.state.value as SaveFailed;
    expect(failed.failure.kind, OnlineFailureKind.rateLimited);
    expect(failed.count, 2);

    done = l.retry();
    await settle();
    expect(client.details.last.next, 'p2', reason: 'again from the snapshot');
    expect((l.state.value as SaveLoading).count, 1);
    client.details.last.answer(detailOk(tracks: ['x']));
    await done;
    expect(ids(l.state.value), ['a', 'x']);
  });

  test('disposing cancels the run in flight', () async {
    final l = loader();
    unawaited(l.start());
    await settle();
    l.dispose();
    expect(client.details.single.cancel.isCancelled, isTrue);
  });

  test('only tracks of a page are kept', () async {
    final l = loader();
    final done = l.start();
    await settle();
    client.details.last.answer(
      const OnlineOk(
        DetailRead(
          OnlineDetail(
            tracks: [
              OnlineCard(kind: OnlineCardKind.track, id: 'b', title: 'Track B'),
              OnlineCard(
                kind: OnlineCardKind.album,
                id: 'alb-x',
                title: 'Album X',
              ),
              OnlineCard(
                kind: OnlineCardKind.artist,
                id: 'art-y',
                title: 'Artist Y',
              ),
              OnlineCard(kind: OnlineCardKind.track, id: 'c', title: 'Track C'),
            ],
          ),
        ),
      ),
    );
    await done;
    expect(ids(l.state.value), ['a', 'b', 'c']);
    expect(
      (l.state.value as SaveDone).cards.every(
        (c) => c.kind == OnlineCardKind.track,
      ),
      isTrue,
    );
  });
}
