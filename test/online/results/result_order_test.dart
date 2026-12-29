import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/results/result_order.dart';
import 'package:hilody/src/online/domain/results/search_hit.dart';

SearchHit lib(int id) => LibrarySongHit(TrackId(id));

SearchHit src(String install, String id) => SourceCardHit(
  install,
  OnlineCard(kind: OnlineCardKind.track, id: id, title: id),
);

PlaceHits got(List<SearchHit> hits) => (hits: hits, pending: false);
const PlaceHits asking = (hits: [], pending: true);

List<String> names(List<SearchHit?> rows) => [
  for (final hit in rows)
    switch (hit) {
      null => '-',
      LibrarySongHit(:final id) => 'L${id.value}',
      SourceCardHit(:final installId, :final card) => '$installId:${card.id}',
      _ => '?',
    },
];

void main() {
  test('one result of each place in turn, in the order of the places', () {
    final list = orderHits([
      got([lib(1), lib(2), lib(3)]),
      got([src('a', '1')]),
      got([src('b', '1'), src('b', '2')]),
    ]);
    expect(names(list.rows), ['L1', 'a:1', 'b:1', 'L2', 'b:2', 'L3']);
    expect(list.locked, isTrue);
  });

  test('once the wait is over a late place joins the end', () {
    final waiting = [
      got([lib(1), lib(2)]),
      asking,
      got([src('b', '1')]),
    ];
    expect(orderHits(waiting).order, isEmpty);
    final locked = orderHits(waiting, expired: true);
    expect(locked.locked, isTrue);
    expect(names(locked.rows), ['L1', 'b:1', 'L2']);

    final late = orderHits(
      [
        got([lib(1), lib(2)]),
        got([src('a', '1'), src('a', '2')]),
        got([src('b', '1')]),
      ],
      shown: locked.order,
      expired: true,
    );
    expect(names(late.rows), ['L1', 'b:1', 'L2', 'a:1', 'a:2']);
  });

  test('a place still asked holds two grey rows at its turns', () {
    final library = got([lib(1), lib(2), lib(3)]);
    final before = orderHits([
      library,
      asking,
      got([src('b', '1')]),
    ]);
    expect(names(before.rows), ['L1', '-', 'b:1', 'L2', '-', 'L3']);
    expect(before.locked, isFalse);

    final after = orderHits([
      library,
      got([src('a', '1'), src('a', '2')]),
      got([src('b', '1')]),
    ]);
    // The library rows stay where they were.
    for (var i = 0; i < before.rows.length; i++) {
      if (before.rows[i] is LibrarySongHit) {
        expect(after.rows[i]!.key, before.rows[i]!.key);
      }
    }
  });

  test('what a chip has seen comes first, once, in the order it had', () {
    final seen = [src('a', '1').key, lib(1).key];
    final list = orderHits([
      got([lib(1), lib(2)]),
      got([src('a', '1'), src('a', '2')]),
    ], shown: seen);
    expect(names(list.rows), ['a:1', 'L1', 'L2', 'a:2']);
  });

  test('a next page goes below, its fast places before the slow ones', () {
    final shown = [lib(1).key, src('a', '1').key, src('b', '1').key];
    final list = orderHits([
      got([lib(1)]),
      got([src('a', '1'), src('a', '2')]),
      (hits: [src('b', '1')], pending: true),
    ], shown: shown);
    expect(names(list.rows), ['L1', 'a:1', 'b:1', 'a:2', '-', '-']);
    expect(list.order, shown);
  });

  test('a result gone for now keeps its place', () {
    final shown = [src('a', '1').key, lib(1).key];
    final without = orderHits([
      got([lib(1)]),
      got([]),
    ], shown: shown);
    expect(names(without.rows), ['L1']);
    final back = orderHits([
      got([lib(1)]),
      got([src('a', '1')]),
    ], shown: without.order);
    expect(names(back.rows), ['a:1', 'L1']);
  });
}
