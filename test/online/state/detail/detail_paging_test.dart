import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';

import 'detail_support.dart';

void main() {
  test('loadMore asks for the next page with its token and appends', () async {
    final rig = DetailRig();
    await rig.openWith(detailOk(tracks: ['a'], next: 'p2'));
    rig.controller.loadMore();
    await settle();
    expect(rig.client.details[1].next, 'p2');
    expect(rig.loaded.paging, isA<PagingLoading>());
    rig.client.details[1].answer(
      detailOk(tracks: ['b'], next: 'p3', head: false),
    );
    await settle();
    expect(rig.loaded.rows.map((c) => c.id), ['a', 'b']);
    expect(rig.loaded.next, 'p3');
    expect(rig.loaded.paging, isA<PagingIdle>());
  });

  test(
    'no next page, or a load in flight: loadMore asks for nothing',
    () async {
      final rig = DetailRig();
      await rig.openWith(detailOk(tracks: ['a']));
      rig.controller.loadMore();
      await settle();
      expect(rig.client.details, hasLength(1));

      final rig2 = DetailRig();
      await rig2.openWith(detailOk(tracks: ['a'], next: 'p2'));
      rig2.controller.loadMore();
      rig2.controller.loadMore();
      await settle();
      expect(rig2.client.details, hasLength(2));
    },
  );

  test('loadMore before the first page arrived does nothing', () async {
    final rig = DetailRig()..open();
    await settle();
    rig.controller.loadMore();
    await settle();
    expect(rig.client.details, hasLength(1));
  });

  test('a repeated next token ends paging', () async {
    final rig = DetailRig();
    await rig.openWith(detailOk(tracks: ['a'], next: 'p2'));
    rig.controller.loadMore();
    await settle();
    rig.client.details[1].answer(
      detailOk(tracks: ['b'], next: 'p2', head: false),
    );
    await settle();
    expect(rig.loaded.next, isNull);
    expect(rig.loaded.capped, isTrue);
    expect(rig.loaded.rows, hasLength(2));
  });

  test('a page with no new card ends paging', () async {
    final rig = DetailRig();
    await rig.openWith(detailOk(tracks: ['a'], next: 'p2'));
    rig.controller.loadMore();
    await settle();
    rig.client.details[1].answer(
      detailOk(tracks: ['a'], next: 'p3', head: false),
    );
    await settle();
    expect(rig.loaded.next, isNull);
    expect(rig.loaded.capped, isTrue);
  });

  test('the last page ends paging without the capped mark', () async {
    final rig = DetailRig();
    await rig.openWith(detailOk(tracks: ['a'], next: 'p2'));
    rig.controller.loadMore();
    await settle();
    rig.client.details[1].answer(detailOk(tracks: ['b'], head: false));
    await settle();
    expect(rig.loaded.next, isNull);
    expect(rig.loaded.capped, isFalse);
  });

  test('50 pages is the end, even with fresh tokens', () async {
    final rig = DetailRig();
    await rig.openWith(detailOk(tracks: ['t0'], next: 'p1'));
    for (var i = 1; i < 60 && rig.loaded.next != null; i++) {
      rig.controller.loadMore();
      await settle();
      rig.client.details.last.answer(
        detailOk(tracks: ['t$i'], next: 'p${i + 1}', head: false),
      );
      await settle();
    }
    expect(rig.loaded.pages, 50);
    expect(rig.loaded.next, isNull);
    expect(rig.loaded.capped, isTrue);
  });

  test('a failed page keeps the rows; a 429 waits before retry', () async {
    final rig = DetailRig();
    await rig.openWith(detailOk(tracks: ['a'], next: 'p2'));
    rig.controller.loadMore();
    await settle();
    rig.client.details[1].answer(
      const OnlineFailed(
        OnlineFailure(
          OnlineFailureKind.rateLimited,
          retryAfter: Duration(minutes: 1),
        ),
      ),
    );
    await settle();
    expect(rig.loaded.rows, hasLength(1));
    expect((rig.loaded.paging as PagingFailed).retryAt, isNotNull);
    await rig.controller.retry();
    expect(rig.client.details, hasLength(2));
  });
}
