import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/detail/detail_queue.dart';
import 'package:kanaru/src/online/state/detail/detail_state.dart';

import 'detail_support.dart';

DetailLoaded loadedWith(List<String> rows, List<PageSection> sections) =>
    DetailLoaded(
      header: header,
      rows: [for (final r in rows) song(r)],
      sections: sections,
    );

void main() {
  final sections = [
    const PageSection(layout: SectionLayout.top, cards: []),
    PageSection(layout: SectionLayout.list, cards: [song('s1'), song('a')]),
    PageSection(
      layout: SectionLayout.top,
      cards: [song('s2'), albumCard('alb')],
    ),
    PageSection(layout: SectionLayout.shelf, cards: [song('shelf')]),
  ];

  test('a row tap plays the loaded track rows', () {
    final s = loadedWith(['a', 'b'], sections);
    expect(detailRowQueue(s).map((c) => c.id), ['a', 'b']);
  });

  test('an album plays its tracks only, never the sections', () {
    final s = loadedWith(['a', 'b'], sections);
    expect(detailPlayAll(albumKey, s).map((c) => c.id), ['a', 'b']);
  });

  test('an artist plays tracks, then list and top track cards, once each', () {
    final s = loadedWith(['a', 'b'], sections);
    expect(detailPlayAll(artistKey, s).map((c) => c.id), [
      'a',
      'b',
      's1',
      's2',
    ]);
  });

  test('an artist with no tracks plays the section cards', () {
    final s = loadedWith(const [], sections);
    expect(detailPlayAll(artistKey, s).map((c) => c.id), ['s1', 'a', 's2']);
  });

  test('a page with nothing to play gives an empty queue', () {
    final s = loadedWith(const [], const []);
    expect(detailPlayAll(albumKey, s), isEmpty);
    expect(detailPlayAll(artistKey, s), isEmpty);
    expect(
      detailRowQueue(s).where((c) => c.kind != OnlineCardKind.track),
      isEmpty,
    );
  });
}
