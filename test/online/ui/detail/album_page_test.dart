import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:go_router/go_router.dart' show ImperativeRouteMatch;
import 'package:hilody/src/online/domain/contract/script_call.dart';
import 'package:hilody/src/online/state/paged/more_route.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../packages/hilody_ui/test/support/finders.dart'
    show byIconButton;
import '../online_ui_support.dart' show iconButton, sourceId;
import '../results_test_support.dart' show searchKey;
import 'detail_support.dart';

final _l10n = lookupAppLocalizations(const Locale('vi'));

const _head = DetailHeader(
  title: 'After Hours',
  artists: [CardRef(id: 'ar1', name: 'The Weeknd')],
  year: 2020,
  trackCount: 4,
);

List<OnlineCard> _tracks(int n) => [
  for (var i = 0; i < n; i++) albumSong(i, lyrics: i == 1),
];

Future<DetailHarness> _open(
  WidgetTester tester, {
  int rows = 4,
  String? next,
  List<PageSection> sections = const [],
  DetailHeader head = _head,
  double width = 412,
  double textScale = 1,
  List<Override> overrides = const [],
  KRowNumberStyle numberStyle = KRowNumberStyle.onCover,
}) async {
  final h = await pumpDetail(
    tester,
    nameHint: 'After Hours',
    width: width,
    textScale: textScale,
    overrides: overrides,
    numberStyle: numberStyle,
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
  testWidgets('track rows on an album page show no album text', (tester) async {
    final h = await pumpDetail(tester, nameHint: 'After Hours');
    await h.answer(
      tester,
      answerWith(
        head: _head,
        tracks: [
          albumSong(0, album: 'Dawn FM'),
          albumSong(1, album: 'Dawn FM'),
        ],
      ),
    );
    expect(find.text('Alone Again'), findsOneWidget);
    expect(find.text('Dawn FM'), findsNothing);
  });

  testWidgets('while loading it shows the skeleton and an empty header', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpDetail(tester, nameHint: 'After Hours');
    expect(find.bySemanticsLabel(_l10n.onlineLoading), findsOneWidget);
    expect(find.text('After Hours'), findsNothing);
    expect(find.byType(KMediaCardSkeletonList), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the hero says what the album is and who made it', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text('After Hours'), findsOneWidget);
    expect(find.text('The Weeknd'), findsWidgets);
    // Source, year, count and the length (every row is loaded with one).
    expect(
      find.text('Album · Audius · 2020 · 4 bài · 12 phút'),
      findsOneWidget,
    );
  });

  testWidgets('the length waits until every page is loaded', (tester) async {
    await _open(tester, next: 'n1');
    expect(find.text('Album · Audius · 2020 · 4 bài'), findsOneWidget);
  });

  testWidgets('rows have a cover and a number badge, no lyrics tag, and play', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final h = await _open(tester);
    // The number is a badge on the cover, not a numbered column.
    final badges = tester
        .widgetList<KCoverNumberBadge>(find.byType(KCoverNumberBadge))
        .map((b) => b.number);
    expect(badges, [1, 2, 3, 4]);
    expect(
      tester.widgetList<KCoverNumberBadge>(find.byType(KCoverNumberBadge)),
      everyElement(isA<KCoverNumberBadge>().having((b) => b.top, 'top', false)),
    );
    final cards = tester.widgetList<KMediaCard>(find.byType(KMediaCard));
    expect(cards.map((c) => c.position), [1, 2, 3, 4]);
    expect(cards.map((c) => c.positionMax), everyElement(4));
    expect(cards.map((c) => c.ranked), everyElement(isFalse));
    // The number is read as part of the merged row label.
    expect(tester.getSemantics(find.text('Alone Again')).label, contains('1'));
    expect(
      tester.getSemantics(find.text('Scared To Live')).label,
      contains('4'),
    );
    // A track whose plugin sent `hasLyrics` has no tag: the label is gone.
    expect(find.text('Lời'), findsNothing);
    expect(find.byType(KCover), findsWidgets);
    await tester.tap(find.text('Too Late'));
    await tester.pump();
    final call = h.play.calls.single;
    expect(call.tapped, 1);
    expect(call.cards.map((c) => c.id), ['t0', 't1', 't2', 't3']);
    expect(call.shuffle, isFalse);
    expect(call.page, (kind: OnlineCardKind.album, title: 'After Hours'));
    handle.dispose();
  });

  testWidgets('in the column style the numbers replace the covers', (
    tester,
  ) async {
    await _open(tester, numberStyle: KRowNumberStyle.column);
    final cards = tester.widgetList<KMediaCard>(find.byType(KMediaCard));
    expect(cards.map((c) => c.position), [1, 2, 3, 4]);
    expect(find.byKey(KMediaCard.numberColumnKey), findsNWidgets(4));
    expect(find.byKey(KMediaCard.numberBadgeKey), findsNothing);
    expect(find.text('Lời'), findsNothing);
  });

  testWidgets('the playing album row has the overlay and its number badge', (
    tester,
  ) async {
    final h = await _open(
      tester,
      overrides: [
        isCurrentTrackProvider(const TrackId(7)).overrideWithValue(true),
      ],
    );
    final row = tester.widget<OnlineCardRow>(find.byType(OnlineCardRow).at(1));
    expect(find.byType(KEqualizerIcon), findsNothing);
    h.container.read(playedIdsProvider(row.listKey).notifier).record({
      't1': const TrackId(7),
    });
    await tester.pump();
    expect(find.byType(KEqualizerIcon), findsOneWidget);
    expect(find.byType(KCoverNumberBadge), findsNWidgets(4));
  });

  testWidgets('the playing mark stays after every song row scrolled away', (
    tester,
  ) async {
    final h = await _open(
      tester,
      rows: 2,
      overrides: [
        isCurrentTrackProvider(const TrackId(7)).overrideWithValue(true),
      ],
      sections: [
        PageSection(
          title: 'More',
          layout: SectionLayout.list,
          cards: [
            for (var i = 0; i < 40; i++)
              OnlineCard(
                kind: OnlineCardKind.album,
                id: 'more$i',
                title: 'Album $i',
              ),
          ],
        ),
      ],
    );
    final row = tester.widget<OnlineCardRow>(find.byType(OnlineCardRow).first);
    h.container.read(playedIdsProvider(row.listKey).notifier).record({
      't1': const TrackId(7),
    });
    await tester.pump();
    expect(find.byType(KEqualizerIcon), findsOneWidget);
    final list = find.byType(CustomScrollView);
    await tester.drag(list, const Offset(0, -20000));
    await tester.pumpAndSettle();
    expect(find.text('Alone Again'), findsNothing);
    await tester.drag(list, const Offset(0, 20000));
    await tester.pumpAndSettle();
    expect(find.byType(KEqualizerIcon), findsOneWidget);
  });

  testWidgets('a row takes one number only', (tester) async {
    expect(
      () => OnlineCardRow(
        card: albumSong(0),
        listKey: const SearchListKey(searchKey),
        rank: 1,
        number: 1,
      ),
      throwsAssertionError,
    );
  });

  testWidgets('the hero plays from the top and shuffles from a random row', (
    tester,
  ) async {
    final h = await _open(tester);
    await tester.tap(find.byIcon(KIcons.play));
    await tester.pump();
    await tester.tap(find.byTooltip(_l10n.libraryShuffle));
    await tester.pump();
    expect(h.play.calls.first.tapped, isNull);
    expect(h.play.calls.first.shuffle, isFalse);
    expect(h.play.calls.last.shuffle, isTrue);
    expect(h.play.calls.last.cards, hasLength(4));
    for (final call in h.play.calls) {
      expect(call.page, (kind: OnlineCardKind.album, title: 'After Hours'));
    }
  });

  testWidgets('play and shuffle are off while no track is loaded', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(
      tester,
      rows: 0,
      sections: [
        PageSection(
          title: 'Album khác',
          layout: SectionLayout.shelf,
          cards: const [
            OnlineCard(kind: OnlineCardKind.album, id: 'a2', title: 'Starboy'),
          ],
        ),
      ],
    );
    // ▶ carries its word, ⤮ is named by its tooltip.
    for (final button in [
      find.byIcon(KIcons.play),
      find.byTooltip(_l10n.libraryShuffle),
    ]) {
      expect(
        tester.getSemantics(button),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
    }
    handle.dispose();
  });

  testWidgets('the artist name opens the artist page', (tester) async {
    final h = await _open(tester);
    await tester.tap(find.text('The Weeknd').first);
    await tester.pump();
    await tester.pump();
    expect(h.location, '/online/source/$sourceId/artist/ar1');
  });

  testWidgets('without the artist script the name is plain text', (
    tester,
  ) async {
    final h = await pumpDetail(
      tester,
      nameHint: 'After Hours',
      capabilities: const OnlineCapabilities(album: true),
    );
    await h.answer(tester, answerWith(head: _head, tracks: _tracks(2)));
    await tester.tap(find.text('The Weeknd').first);
    await tester.pump();
    expect(h.location, '/online/source/$sourceId/album/alb-1');
  });

  testWidgets('sections come after the rows and a repeat of them is gone', (
    tester,
  ) async {
    await _open(
      tester,
      rows: 2,
      sections: [
        PageSection(
          title: 'Repeat',
          layout: SectionLayout.list,
          cards: _tracks(2),
        ),
        PageSection(
          title: 'Album khác của The Weeknd',
          layout: SectionLayout.shelf,
          cards: const [
            OnlineCard(kind: OnlineCardKind.album, id: 'a2', title: 'Starboy'),
          ],
        ),
      ],
    );
    expect(find.text('Repeat'), findsNothing);
    expect(find.text('Album khác của The Weeknd'), findsOneWidget);
    expect(find.text('Starboy'), findsOneWidget);
  });

  testWidgets('a shelf has a `›` that opens its Xem tất cả', (tester) async {
    final h = await _open(
      tester,
      rows: 2,
      sections: [
        PageSection(
          title: 'Album khác của The Weeknd',
          layout: SectionLayout.shelf,
          cards: const [
            OnlineCard(kind: OnlineCardKind.album, id: 'a2', title: 'Starboy'),
          ],
        ),
      ],
    );
    expect(byIconButton('Xem tất cả'), findsOneWidget);
    await tester.tap(byIconButton('Xem tất cả'));
    await tester.pumpAndSettle();
    expect(h.location, '/online/source/$sourceId/more');
    expect(find.text('Hết danh sách'), findsOneWidget);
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
      kind: OnlineCardKind.album,
      title: 'After Hours',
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
      kind: OnlineCardKind.album,
      name: 'After Hours',
    ));
  });

  testWidgets('the next page loads near the end; no end-of-list line', (
    tester,
  ) async {
    final h = await _open(tester, next: 'n1');
    expect(find.text(_l10n.onlineLoadingMore), findsOneWidget);
    // The short list is inside one viewport of its end: the page asks.
    final second = h.client.details.last;
    expect(second.next, 'n1');
    second.answer(
      answerWith(
        head: _head,
        tracks: [for (var i = 4; i < 6; i++) albumSong(i)],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Alone Again 4'), findsOneWidget);
    expect(find.text(_l10n.onlineLoadingMore), findsNothing);
    expect(find.text('Hết danh sách'), findsNothing);
  });

  for (final width in [412.0, 1280.0]) {
    testWidgets('a long list at ${width.round()} dp asks for one page only '
        'until the list is scrolled near its end', (tester) async {
      final h = await _open(tester, rows: 60, next: 'n1', width: width);
      await tester.pump();
      expect(h.client.details, hasLength(1));
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, -20000),
      );
      await tester.pump();
      await tester.pump();
      expect(h.client.details, hasLength(2));
      expect(h.client.details.last.next, 'n1');
    });
  }

  testWidgets('a wide window keeps the hero in the 320 dp column', (
    tester,
  ) async {
    await _open(tester, width: 1280, rows: 3);
    expect(tester.getSize(find.byType(KDetailHero)).width, 320);
  });

  testWidgets('a long Vietnamese name at 200 % wraps without overflow', (
    tester,
  ) async {
    await _open(
      tester,
      textScale: 2,
      head: const DetailHeader(
        title: 'Những bản tình ca đẹp nhất của thập niên chín mươi',
        artists: [CardRef(id: 'ar1', name: 'Nghệ sĩ có một cái tên rất dài')],
        description:
            'Một album được thu âm trong nhiều năm, gồm những bài hát.',
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the name moves to the header once it scrolls away', (
    tester,
  ) async {
    await _open(tester, rows: 30);
    final inHeader = find.descendant(
      of: find.byType(PageHeader),
      matching: find.text('After Hours'),
    );
    expect(inHeader, findsNothing);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(inHeader, findsOneWidget);
  });

  testWidgets('back returns to the page below', (tester) async {
    final h = await _open(tester);
    await tester.tap(iconButton(KIcons.back));
    await tester.pumpAndSettle();
    expect(h.location, '/online');
  });
}
