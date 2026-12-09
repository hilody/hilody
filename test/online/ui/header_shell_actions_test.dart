import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_detail.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/see_all/see_all_ref.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../state/browse/browse_fixtures.dart'
    show flatPage, pageOk, sectionPage;
import 'detail/detail_support.dart';
import 'genre/genre_support.dart';
import 'online_ui_support.dart' show sourceId;
import 'results_test_support.dart' show songs;
import 'see_all/more_page_support.dart';

/// Stand-ins for the shell's trailing buttons (the plugin mark, search).
final _shell = [
  KIconButton(icon: KIcons.search, tooltip: 'shell-mark', onPressed: () {}),
];

Finder get _shellMark => find.byWidgetPredicate(
  (w) => w is KIconButton && w.tooltip == 'shell-mark',
);

Finder get _back =>
    find.byWidgetPredicate((w) => w is KIconButton && w.icon == KIcons.back);

void _onlyBack() {
  expect(_shellMark, findsNothing);
  expect(_back, findsOneWidget);
}

const _widths = [412.0, 1400.0];

void main() {
  for (final w in _widths) {
    group('online pages show [←] only, ${w.toInt()} wide', () {
      testWidgets('album page', (tester) async {
        final h = await pumpDetail(
          tester,
          nameHint: 'After Hours',
          width: w,
          shellTrailing: _shell,
        );
        await h.answer(
          tester,
          answerWith(
            head: const DetailHeader(title: 'After Hours'),
            tracks: const [],
          ),
        );
        _onlyBack();
      });

      testWidgets('genre list', (tester) async {
        final env = await pumpGenre(
          tester,
          location: genresLocation,
          width: w,
          shellTrailing: _shell,
        );
        env.client.genreLists.single.answer(genresOk(sampleGenres().groups));
        await tester.pumpAndSettle();
        _onlyBack();
      });

      testWidgets('genre page', (tester) async {
        final env = await pumpGenre(
          tester,
          location: genreLocation('lofi'),
          width: w,
          shellTrailing: _shell,
        );
        env.client.pages.single.answer(pageOk(flatPage(['a'])));
        await tester.pumpAndSettle();
        _onlyBack();
      });

      testWidgets('more page', (tester) async {
        final env = await openMore(tester, width: w, shellTrailing: _shell);
        env.client.pages.single.answer(pageOk(songsPage(3)));
        await tester.pumpAndSettle();
        _onlyBack();
      });

      testWidgets('see-all page', (tester) async {
        final env = await pumpGenre(
          tester,
          location: genreLocation('lofi'),
          width: w,
          shellTrailing: _shell,
        );
        env.client.pages.single.answer(
          pageOk(
            sectionPage([
              PageSection(
                title: 'Shelf',
                layout: SectionLayout.shelf,
                cards: songs(3, prefix: 'sh'),
              ),
              PageSection(
                title: 'Hot',
                layout: SectionLayout.list,
                cards: songs(4, prefix: 'hot'),
              ),
            ]),
          ),
        );
        await tester.pumpAndSettle();
        unawaited(
          env.h.router.push(
            OnlineLocations.seeAll(sourceId, const GenreSeeAll('lofi', 1)),
          ),
        );
        await tester.pumpAndSettle();
        _onlyBack();
      });
    });
  }
}
