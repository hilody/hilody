import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/genre_list.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/see_all/see_all_ref.dart';
import 'package:kanaru/src/online/ui/genre/genre_head_line.dart';
import 'package:kanaru/src/online/ui/rows/online_card_row.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../packages/kanaru_ui/test/support/finders.dart'
    show byIconButton;
import '../../state/browse/browse_fixtures.dart'
    show failed, flatPage, pageOk, sectionPage, call;
import '../online_ui_support.dart'
    show sourceId, testConfigStatus, TestConfigStatus, configStatus, iconButton;
import '../results_test_support.dart' show songs;
import 'genre_support.dart';

const _empty = 'Trang này chưa có nội dung.';
final _lofi = genreOf('Lo-Fi', group: 'Mood', input: 'lofi');

Future<GenreEnv> _open(
  WidgetTester tester, {
  OnlineGenre? genre,
  double width = 412,
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) => pumpGenre(
  tester,
  location: genreLocation('lofi'),
  extra: genre ?? _lofi,
  width: width,
  textScale: textScale,
  brightness: brightness,
);

Future<void> _answer(
  WidgetTester tester,
  GenreEnv env,
  OnlinePage page, {
  int call = 0,
}) async {
  env.client.pages[call].answer(pageOk(page));
  await tester.pumpAndSettle();
}

Color _dot(WidgetTester tester) => tester
    .widgetList<DecoratedBox>(
      find.descendant(
        of: find.byType(GenreHeadLine),
        matching: find.byType(DecoratedBox),
      ),
    )
    .map((d) => d.decoration)
    .whereType<BoxDecoration>()
    .firstWhere((d) => d.shape == BoxShape.circle)
    .color!;

PageSection _list(String title, int n) => PageSection(
  title: title,
  layout: SectionLayout.list,
  cards: songs(n, prefix: title),
);

PageSection _shelf() => PageSection(
  title: 'Shelf',
  layout: SectionLayout.shelf,
  cards: songs(3, prefix: 'sh'),
);

void main() {
  group('head line', () {
    testWidgets('shows the name-seeded dot and "<source> · <group>"', (
      tester,
    ) async {
      final env = await _open(tester);
      await _answer(tester, env, flatPage(['a']));
      expect(find.text('Audius · Mood'), findsOneWidget);
      expect(
        _dot(tester),
        KCoverPlaceholderColors.of('Lo-Fi', Brightness.light).ink,
      );
      expect(find.text('Lo-Fi'), findsOneWidget); // header
    });

    testWidgets('without extra: title Thể loại, primary dot', (tester) async {
      final env = await pumpGenre(tester, location: genreLocation('lofi'));
      await _answer(tester, env, flatPage(['a']));
      expect(find.text('Audius · Thể loại'), findsOneWidget);
      expect(
        _dot(tester),
        Theme.of(tester.element(find.byType(GenreHeadLine)))
            .colorScheme
            .primary,
      );
      expect(find.text('Thể loại'), findsOneWidget); // header
    });

    testWidgets('is above the loading skeleton, before the answer', (
      tester,
    ) async {
      await _open(tester);
      expect(find.text('Audius · Mood'), findsOneWidget);
      expect(find.text('Lo-Fi'), findsOneWidget);
      expect(find.bySemanticsLabel('Đang tải'), findsOneWidget);
    });

    testWidgets('is not on the empty page', (tester) async {
      final env = await _open(tester);
      await _answer(tester, env, flatPage([]));
      expect(find.text(_empty), findsOneWidget);
      expect(find.byType(GenreHeadLine), findsNothing);
      expect(find.text('Lo-Fi'), findsOneWidget); // header keeps the name
    });
  });

  group('one list answer: the flat page', () {
    testWidgets('shows the play bar, every row and no section heading', (
      tester,
    ) async {
      final env = await _open(tester);
      await _answer(tester, env, OnlinePage(sections: [_list('Trending', 7)]));
      expect(find.byType(OnlineCardRow), findsNWidgets(7));
      expect(find.text('7 bài'), findsOneWidget);
      expect(find.text('Trending'), findsNothing);
      expect(byIconButton('Phát'), findsOneWidget);
      expect(find.text('Hết danh sách'), findsOneWidget);
    });

    testWidgets('with a next page the bar says N+ and the footer loads', (
      tester,
    ) async {
      final env = await _open(tester);
      await _answer(
        tester,
        env,
        OnlinePage(sections: [_list('Hot', 4)], next: 'p2'),
      );
      expect(find.text('4+ bài'), findsOneWidget);
      expect(find.text('Hết danh sách'), findsNothing);
      // The page is short, so the end is near: the next page was asked.
      expect(env.client.pages, hasLength(2));
      expect(env.client.pages[1].next, 'p2');
      expect(find.text('Đang tải thêm…'), findsOneWidget);
      await _answer(
        tester,
        env,
        OnlinePage(sections: [_list('More', 3)]),
        call: 1,
      );
      expect(find.text('7 bài'), findsOneWidget);
      expect(find.text('Hết danh sách'), findsOneWidget);
    });

    testWidgets('a failed next page keeps the rows and offers a retry', (
      tester,
    ) async {
      final env = await _open(tester);
      await _answer(
        tester,
        env,
        OnlinePage(sections: [_list('Hot', 4)], next: 'p2'),
      );
      env.client.pages[1].answer(failed(OnlineFailureKind.network));
      await tester.pumpAndSettle();
      expect(find.byType(OnlineCardRow), findsNWidgets(4));
      expect(find.text('Không tải được trang tiếp theo.'), findsOneWidget);
      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      expect(env.client.pages, hasLength(3));
      expect(env.client.pages[2].next, 'p2');
    });

    testWidgets('a row tap plays the shown queue from that row', (
      tester,
    ) async {
      final env = await _open(tester);
      await _answer(tester, env, OnlinePage(sections: [_list('Hot', 7)]));
      await tester.tap(find.text('Save Your Tears 1'));
      await tester.pump();
      final call = env.play.calls.single;
      expect(call.tapped, 1);
      expect(call.cards, hasLength(7));
      expect(env.play.shuffles, [false]);
    });

    testWidgets('a song in a shelf of a genre page plays under the plugin', (
      tester,
    ) async {
      final env = await _open(tester);
      await _answer(
        tester,
        env,
        OnlinePage(
          sections: [
            PageSection(
              title: 'Videos',
              layout: SectionLayout.shelf,
              cards: songs(3, prefix: 'v'),
            ),
          ],
        ),
      );
      await tester.tap(find.text('Save Your Tears 1'));
      await tester.pump();
      expect(env.play.calls.single.page, isNull);
    });

    testWidgets('shuffle on a genre page plays under the plugin', (
      tester,
    ) async {
      final env = await _open(tester);
      await _answer(tester, env, OnlinePage(sections: [_list('Hot', 7)]));
      await tester.tap(byIconButton('Phát ngẫu nhiên'));
      await tester.pump();
      expect(env.play.calls.single.page, isNull);
    });

    testWidgets('play-all and shuffle use the same queue', (tester) async {
      final env = await _open(tester);
      await _answer(tester, env, OnlinePage(sections: [_list('Hot', 7)]));
      await tester.tap(byIconButton('Phát ngẫu nhiên'));
      await tester.pump();
      expect(env.play.shuffles, [true]);
      expect(env.play.calls.single.cards, hasLength(7));
    });
  });

  group('several sections: the Khám phá-style page', () {
    testWidgets('has no play bar and no paging', (tester) async {
      final env = await _open(tester);
      await _answer(
        tester,
        env,
        OnlinePage(sections: [_list('Hot', 3), _shelf()], next: 'p2'),
      );
      expect(find.text('Hot'), findsOneWidget);
      expect(find.text('Shelf'), findsOneWidget);
      expect(byIconButton('Phát'), findsNothing);
      expect(env.client.pages, hasLength(1));
    });

    testWidgets('a 6-row list is cut to five with › to Xem tất cả', (
      tester,
    ) async {
      final env = await _open(tester);
      await _answer(tester, env, sectionPage([_list('Hot', 6), _shelf()]));
      expect(find.byType(OnlineCardRow), findsNWidgets(5));
      await tester.tap(iconButton(KIcons.chevronRight).first);
      await tester.pumpAndSettle();
      expect(
        env.h.locationWithQuery,
        OnlineLocations.seeAll(sourceId, const GenreSeeAll('lofi', 0)),
      );
      expect(find.byType(OnlineCardRow), findsNWidgets(6));
    });

    testWidgets('a shelf has a › to its own Xem tất cả', (tester) async {
      final env = await _open(tester);
      await _answer(tester, env, sectionPage([_list('Hot', 3), _shelf()]));
      await tester.tap(iconButton(KIcons.chevronRight));
      await tester.pumpAndSettle();
      expect(
        env.h.locationWithQuery,
        OnlineLocations.seeAll(sourceId, const GenreSeeAll('lofi', 1)),
      );
    });
  });

  group('empty', () {
    testWidgets('an all-lazy sections answer says so, no head line', (
      tester,
    ) async {
      final env = await _open(tester);
      await _answer(
        tester,
        env,
        sectionPage([
          PageSection(
            layout: SectionLayout.list,
            cards: const [],
            lazy: call('more', 'x'),
          ),
        ]),
      );
      expect(find.text(_empty), findsOneWidget);
      expect(find.byType(GenreHeadLine), findsNothing);
    });
  });

  group('first load', () {
    testWidgets('a failure leaves the back button only; retry runs again', (
      tester,
    ) async {
      final env = await _open(tester);
      env.client.pages.single.answer(failed(OnlineFailureKind.busy));
      await tester.pumpAndSettle();
      expect(find.text('Lo-Fi'), findsNothing);
      expect(find.textContaining('Lo-Fi'), findsOneWidget);
      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      expect(env.client.pages, hasLength(2));
    });

    testWidgets('a missing setting shows the strip and runs nothing', (
      tester,
    ) async {
      final env = await pumpGenre(
        tester,
        location: genreLocation('lofi'),
        extra: _lofi,
        overrides: [
          testConfigStatus.overrideWith(
            () => TestConfigStatus(configStatus(missing: ['API key'])),
          ),
        ],
      );
      expect(env.client.calls, isEmpty);
      expect(find.textContaining('API key'), findsWidgets);
    });
  });

  group('routes', () {
    for (final (name, query) in [
      ('an empty input', ''),
      ('an input over 8 KiB', 'x' * 8193),
    ]) {
      testWidgets('$name leaves after the frame', (tester) async {
        final env = await pumpGenre(
          tester,
          location: '/online/source/$sourceId/genre?in=$query',
        );
        await tester.pumpAndSettle();
        expect(env.h.location, '/online');
        expect(env.client.calls, isEmpty);
      });
    }
  });

  group('layout', () {
    for (final dark in [false, true]) {
      testWidgets('200 % text, ${dark ? 'dark' : 'light'}', (tester) async {
        final env = await _open(
          tester,
          textScale: 2,
          brightness: dark ? Brightness.dark : Brightness.light,
        );
        await _answer(tester, env, flatPage(['a', 'b']));
        expect(tester.takeException(), isNull);
        expect(find.byType(OnlineCardRow), findsNWidgets(2));
      });
    }

    testWidgets('desktop rows span the window between the gutters', (
      tester,
    ) async {
      final env = await _open(tester, width: 1920);
      await _answer(tester, env, flatPage(['a', 'b']));
      expect(
        tester.getSize(find.byType(OnlineCardRow).first).width,
        greaterThan(KLayout.readable),
      );
    });
  });
}
