import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:go_router/go_router.dart' show ImperativeRouteMatch;
import 'package:kanaru/src/online/domain/contract/script_call.dart';
import 'package:kanaru/src/online/state/paged/more_route.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_detail.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../../packages/kanaru_ui/test/support/finders.dart'
    show byIconButton;
import '../online_ui_support.dart' show sourceId;
import 'detail_support.dart';

final _l10n = lookupAppLocalizations(const Locale('vi'));

/// An Audius-shaped playlist header: the plugin's subtitle carries a count.
const _audiusHead = DetailHeader(
  title: "Today's Top Hits",
  subtitle: 'Spotify · 12 bài hát',
  artists: [CardRef(id: 'u1', name: 'Spotify')],
);

List<OnlineCard> _tracks(int n) => [
  for (var i = 0; i < n; i++) albumSong(i, plays: 1000 + i),
];

Future<DetailHarness> _open(
  WidgetTester tester, {
  int rows = 4,
  String? next,
  DetailHeader head = _audiusHead,
  List<PageSection> sections = const [],
  String? ownerHint,
  double width = 412,
  double textScale = 1,
}) async {
  final h = await pumpDetail(
    tester,
    kind: OnlineCardKind.playlist,
    id: 'pl-1',
    nameHint: "Today's Top Hits",
    ownerHint: ownerHint,
    capabilities: allPages,
    width: width,
    textScale: textScale,
  );
  await h.answer(
    tester,
    answerWith(
      head: head,
      tracks: _tracks(rows),
      next: next,
      sections: sections,
    ),
  );
  return h;
}

void main() {
  testWidgets('the page runs the playlist script with the id', (tester) async {
    final h = await pumpDetail(
      tester,
      kind: OnlineCardKind.playlist,
      id: 'pl/1 ?',
      capabilities: allPages,
    );
    expect(h.location, '/online/source/$sourceId/playlist/pl%2F1%20%3F');
    expect(h.client.details.single.role, 'playlist');
    expect(h.client.details.single.id, 'pl/1 ?');
  });

  testWidgets('while loading it shows the skeleton, no name yet', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpDetail(
      tester,
      kind: OnlineCardKind.playlist,
      nameHint: "Today's Top Hits",
      capabilities: allPages,
    );
    expect(find.bySemanticsLabel(_l10n.onlineLoading), findsOneWidget);
    expect(find.text("Today's Top Hits"), findsNothing);
    handle.dispose();
  });

  testWidgets('the loading rows are numbered, like the loaded ones', (
    tester,
  ) async {
    await pumpDetail(
      tester,
      kind: OnlineCardKind.playlist,
      nameHint: "Today's Top Hits",
      capabilities: allPages,
    );
    expect(
      tester
          .widget<KMediaCardSkeletonList>(find.byType(KMediaCardSkeletonList))
          .numbered,
      isTrue,
    );
  });

  group('hero', () {
    testWidgets('line 2 is the owner only, never the plugin subtitle', (
      tester,
    ) async {
      await _open(tester);
      expect(find.text('Spotify'), findsOneWidget);
      expect(find.textContaining('12 bài hát'), findsNothing);
      // Line 3 holds the loaded count.
      expect(find.text('Playlist · Audius · 4 bài'), findsOneWidget);
    });

    testWidgets('no artists in the answer: the tapped card owner', (
      tester,
    ) async {
      await _open(
        tester,
        head: const DetailHeader(
          title: "Today's Top Hits",
          subtitle: 'Owner · 12 bài hát',
        ),
        ownerHint: 'Card Owner',
      );
      expect(find.text('Card Owner'), findsOneWidget);
      expect(find.textContaining('12 bài hát'), findsNothing);
    });

    testWidgets('no artists and no card owner: no line 2', (tester) async {
      await _open(
        tester,
        head: const DetailHeader(
          title: "Today's Top Hits",
          subtitle: 'Owner · 12 bài hát',
        ),
      );
      expect(find.textContaining('Owner'), findsNothing);
      expect(find.textContaining('12 bài hát'), findsNothing);
      expect(find.text('Playlist · Audius · 4 bài'), findsOneWidget);
    });

    testWidgets('several owners join with commas, plain text', (tester) async {
      await _open(
        tester,
        head: const DetailHeader(
          title: "Today's Top Hits",
          artists: [
            CardRef(name: 'A'),
            CardRef(id: 'x', name: 'B'),
          ],
        ),
      );
      expect(find.text('A, B'), findsOneWidget);
    });

    testWidgets('line 3 says N+ while pages remain', (tester) async {
      await _open(tester, rows: 20, next: 'p2');
      expect(find.text('Playlist · Audius · 20+ bài'), findsOneWidget);
    });

    testWidgets('buttons: play, shuffle, radio, add to; the owner does not '
        'link to an artist page', (tester) async {
      final h = await _open(tester);
      await tester.tap(find.text('Spotify'));
      await tester.pump();
      expect(h.location, '/online/source/$sourceId/playlist/pl-1');
      await tester.tap(find.byTooltip(_l10n.libraryPlay));
      await tester.pump();
      expect(h.play.calls.single.tapped, 0);
      expect(h.play.calls.single.cards, hasLength(4));
      expect(h.play.calls.single.page, (
        kind: OnlineCardKind.playlist,
        title: "Today's Top Hits",
      ));
    });
  });

  group('rows', () {
    testWidgets('numbered on the cover, no plays suffix, plugin order', (
      tester,
    ) async {
      await _open(tester);
      expect(
        tester
            .widgetList<KCoverNumberBadge>(find.byType(KCoverNumberBadge))
            .map((b) => b.number),
        [1, 2, 3, 4],
      );
      expect(find.textContaining('lượt nghe'), findsNothing);
    });

    testWidgets('are numbered through the row: position and largest number', (
      tester,
    ) async {
      await _open(tester);
      final cards = tester.widgetList<KMediaCard>(find.byType(KMediaCard));
      expect(cards.map((c) => c.position), [1, 2, 3, 4]);
      expect(cards.map((c) => c.positionMax), everyElement(4));
      expect(cards.map((c) => c.ranked), everyElement(isFalse));
    });

    testWidgets('a tap plays the loaded tracks from that row', (tester) async {
      final h = await _open(tester);
      await tester.tap(find.text('Too Late'));
      await tester.pump();
      final call = h.play.calls.single;
      expect(call.tapped, 1);
      expect(call.cards.map((c) => c.id), ['t0', 't1', 't2', 't3']);
      expect(call.page, (
        kind: OnlineCardKind.playlist,
        title: "Today's Top Hits",
      ));
    });

    testWidgets('a shelf has a `›` that opens its Xem tất cả', (tester) async {
      final h = await _open(
        tester,
        rows: 2,
        sections: [
          PageSection(
            title: 'Gợi ý',
            layout: SectionLayout.shelf,
            cards: [albumSong(9)],
          ),
        ],
      );
      expect(byIconButton('Xem tất cả'), findsOneWidget);
      await tester.tap(byIconButton('Xem tất cả'));
      await tester.pumpAndSettle();
      expect(h.location, '/online/source/$sourceId/more');
    });

    testWidgets('a song in Xem tất cả of this page is named after it', (
      tester,
    ) async {
      final h = await _open(
        tester,
        rows: 2,
        sections: [
          PageSection(
            title: 'Gợi ý',
            layout: SectionLayout.shelf,
            cards: [albumSong(9)],
          ),
        ],
      );
      await tester.tap(byIconButton('Xem tất cả'));
      await tester.pumpAndSettle();
      expect(h.location, '/online/source/$sourceId/more');
      await tester.tap(find.text('Too Late 9'));
      await tester.pump();
      expect(h.play.calls.single.page, (
        kind: OnlineCardKind.playlist,
        title: "Today's Top Hits",
      ));
    });

    testWidgets('a › page of this page carries its kind and name', (
      tester,
    ) async {
      final h = await _open(
        tester,
        rows: 2,
        sections: [
          PageSection(
            title: 'Gợi ý',
            layout: SectionLayout.shelf,
            cards: [albumSong(9)],
            moreCall: const ScriptCall(
              installId: sourceId,
              script: 'more',
              input: 'tok',
            ),
          ),
        ],
      );
      await tester.tap(byIconButton('Xem tất cả'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final top =
          h.router.routerDelegate.currentConfiguration.last
              as ImperativeRouteMatch;
      expect(moreRouteOf(top.matches.uri.queryParameters)?.owner, (
        kind: OnlineCardKind.playlist,
        name: "Today's Top Hits",
      ));
    });

    testWidgets('sections come after the rows and are not played by ▶', (
      tester,
    ) async {
      final h = await _open(
        tester,
        rows: 2,
        sections: [
          PageSection(
            title: 'Gợi ý',
            layout: SectionLayout.list,
            cards: [albumSong(9)],
          ),
        ],
      );
      expect(find.text('Gợi ý'), findsOneWidget);
      await tester.tap(find.byTooltip(_l10n.libraryPlay));
      await tester.pump();
      expect(h.play.calls.single.cards, hasLength(2));
    });
  });

  group('paging', () {
    testWidgets('the footer loads more and never says "Hết danh sách"', (
      tester,
    ) async {
      final h = await _open(tester, next: 'n1');
      expect(find.text(_l10n.onlineLoadingMore), findsOneWidget);
      final second = h.client.details.last;
      expect(second.role, 'playlist');
      expect(second.next, 'n1');
      second.answer(
        answerWith(
          head: _audiusHead,
          tracks: [for (var i = 4; i < 6; i++) albumSong(i)],
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Alone Again 4'), findsOneWidget);
      expect(find.text(_l10n.onlineLoadingMore), findsNothing);
      expect(find.text('Hết danh sách'), findsNothing);
      expect(find.text('Playlist · Audius · 6 bài'), findsOneWidget);
    });
  });

  group('states', () {
    testWidgets('a failed first load says it with the card name', (
      tester,
    ) async {
      final h = await pumpDetail(
        tester,
        kind: OnlineCardKind.playlist,
        nameHint: "Today's Top Hits",
        capabilities: allPages,
      );
      await h.answer(tester, failedWith(OnlineFailureKind.gone));
      expect(find.textContaining("Today's Top Hits"), findsWidgets);
      expect(find.text('Playlist · Audius · 4 bài'), findsNothing);
    });

    testWidgets('an answer with no track and no section is the empty view', (
      tester,
    ) async {
      await _open(tester, rows: 0);
      expect(find.text(_l10n.onlineDetailEmpty), findsOneWidget);
    });

    testWidgets('a long Vietnamese title at 200 % wraps without overflow', (
      tester,
    ) async {
      await _open(
        tester,
        textScale: 2,
        head: const DetailHeader(
          title: 'Những bản tình ca đẹp nhất của thập niên chín mươi',
          artists: [CardRef(name: 'Một người dùng có cái tên rất dài')],
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
