import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/browse/browse_queue.dart';
import 'package:kanaru/src/online/state/browse/tab_results.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';

import 'browse_test_support.dart';

PageSection _list(List<String> ids) => PageSection(
  layout: SectionLayout.list,
  cards: [for (final id in ids) track(id)],
);

List<String> _ids(TabLoaded t) => [for (final c in browseQueueCards(t)) c.id];

void main() {
  test('a list section contributes its first five rows only', () {
    final t = tabFromPage(
      sectionPage([
        _list(['1', '2', '3', '4', '5', '6', '7']),
      ]),
    );
    expect(_ids(t), ['1', '2', '3', '4', '5']);
  });

  test('top, lists in screen order; shelves and albums stay out', () {
    final t = tabFromPage(
      sectionPage([
        PageSection(layout: SectionLayout.top, cards: [track('t')]),
        PageSection(
          layout: SectionLayout.shelf,
          cards: [track('s1'), track('s2')],
        ),
        PageSection(
          layout: SectionLayout.list,
          cards: [album('x'), track('l')],
        ),
      ]),
    );
    expect(_ids(t), ['t', 'l']);
  });

  test('a loaded lazy list counts; an unloaded one does not', () {
    final base = tabFromPage(
      sectionPage([
        PageSection(
          layout: SectionLayout.list,
          cards: const [],
          lazy: call('more'),
        ),
        _list(['b']),
      ]),
    );
    expect(_ids(base), ['b']);
    final loaded = base.copyWith(
      lazy: {
        0: LazyLoaded([track('a')]),
      },
    );
    expect(_ids(loaded), ['a', 'b']);
  });

  test('a flat list counts whole; a repeated id counts once', () {
    final t = tabFromPage(flatPage([for (var i = 0; i < 30; i++) '$i']));
    expect(_ids(t).length, 30);
    final dup = tabFromPage(
      sectionPage([
        _list(['a']),
        _list(['a', 'b']),
      ]),
    );
    expect(_ids(dup), ['a', 'b']);
  });
}
